use std::env;
use std::f64::consts::PI;
use std::fs::{self, File, OpenOptions};
use std::io::{BufRead, BufReader, BufWriter, IsTerminal, Read, Seek, SeekFrom, Write};
use std::os::unix::net::UnixStream;
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::thread;
use std::time::{Duration, SystemTime, UNIX_EPOCH};

fn state_dir() -> PathBuf {
    let home = env::var("HOME").unwrap_or_else(|_| "/tmp".to_string());
    PathBuf::from(home).join(".kitten-reader")
}

fn sock_path() -> PathBuf {
    state_dir().join("tts.sock")
}

fn audio_sock_path() -> PathBuf {
    state_dir().join("audio.sock")
}

fn stop_audio_streamer() -> bool {
    let Ok(mut s) = UnixStream::connect(audio_sock_path()) else {
        return false;
    };
    let _ = s.set_read_timeout(Some(Duration::from_millis(200)));
    let _ = s.set_write_timeout(Some(Duration::from_millis(200)));
    if s.write_all(b"STOP\n").is_err() {
        return false;
    }
    let _ = s.flush();
    let mut resp = String::new();
    let mut br = BufReader::new(s);
    let _ = br.read_line(&mut resp);
    resp.starts_with("OK")
}

fn afplay_pid_path() -> PathBuf {
    state_dir().join("afplay.pid")
}

fn reader_pid_path() -> PathBuf {
    state_dir().join("reader.pid")
}

fn daemon_pid_path() -> PathBuf {
    state_dir().join("daemon.pid")
}

fn daemon_lock_path() -> PathBuf {
    state_dir().join("daemon.lock")
}

fn live_state_path() -> PathBuf {
    state_dir().join("state.txt")
}

fn parse_word_ends_csv(csv: &str) -> Vec<u64> {
    csv.split(',')
        .filter_map(|s| s.trim().parse::<u64>().ok())
        .filter(|&ms| ms > 0)
        .collect()
}

fn format_word_ends_csv(ends: &[u64]) -> String {
    if ends.is_empty() {
        return String::new();
    }
    ends.iter()
        .map(|ms| ms.to_string())
        .collect::<Vec<_>>()
        .join(",")
}

fn scale_word_ends_ms(ends: &[u64], flagship: bool, speed: f32) -> Vec<u64> {
    if !flagship || ends.is_empty() {
        return ends.to_vec();
    }
    let denom = f64::from(speed.max(0.5));
    let mut prev = 0u64;
    ends.iter()
        .map(|&ms| {
            let scaled = ((ms as f64) / denom).round().max(1.0) as u64;
            let mono = scaled.max(prev.saturating_add(1));
            prev = mono;
            mono
        })
        .collect()
}

#[allow(clippy::too_many_arguments)]
fn write_live_state_ext(
    state: &str,
    model: &str,
    voice: &str,
    speed: f32,
    word_start: usize,
    word_end: usize,
    duration_ms: u64,
    session_id: u64,
    snippet: &str,
    word_ends_ms: &[u64],
    recalibrate: bool,
) {
    let dir = state_dir();
    let _ = fs::create_dir_all(&dir);
    let short: String = snippet.chars().take(600).collect();
    let safe_model = sanitize_field(model);
    let safe_voice = sanitize_field(voice);
    let safe_short = sanitize_field(&short);
    let timing_csv = format_word_ends_csv(word_ends_ms);
    let recal_flag = if recalibrate { "1" } else { "0" };
    let payload = if timing_csv.is_empty() && !recalibrate {
        format!(
            "{state}\t{safe_model}\t{safe_voice}\t{speed:.2}\t{word_start}\t{word_end}\t{duration_ms}\t{session_id}\t{safe_short}\n"
        )
    } else {
        format!(
            "{state}\t{safe_model}\t{safe_voice}\t{speed:.2}\t{word_start}\t{word_end}\t{duration_ms}\t{session_id}\t{safe_short}\t{timing_csv}\t{recal_flag}\n"
        )
    };
    let tmp = dir.join("state.tmp");
    if fs::write(&tmp, payload).is_ok() {
        let _ = fs::rename(&tmp, live_state_path());
    }
}

#[allow(clippy::too_many_arguments)]
fn write_live_state(
    state: &str,
    model: &str,
    voice: &str,
    speed: f32,
    word_start: usize,
    word_end: usize,
    duration_ms: u64,
    session_id: u64,
    snippet: &str,
) {
    write_live_state_ext(
        state,
        model,
        voice,
        speed,
        word_start,
        word_end,
        duration_ms,
        session_id,
        snippet,
        &[],
        false,
    );
}

fn kill_pid_file(path: &Path, skip_self: bool) -> Option<u32> {
    let Ok(content) = fs::read_to_string(path) else {
        return None;
    };
    let _ = fs::remove_file(path);
    let Ok(pid) = content.trim().parse::<u32>() else {
        return None;
    };
    if skip_self && pid == std::process::id() {
        return None;
    }
    let ok = Command::new("kill")
        .args(["-TERM", &pid.to_string()])
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .status()
        .map(|s| s.success())
        .unwrap_or(false);
    ok.then_some(pid)
}

fn is_pid_alive(pid: u32) -> bool {
    Command::new("kill")
        .args(["-0", &pid.to_string()])
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .status()
        .map(|s| s.success())
        .unwrap_or(false)
}

fn wait_pid_exit(pid: u32, max_ms: u64) -> bool {
    let steps = (max_ms / 50).max(1);
    for _ in 0..steps {
        if !is_pid_alive(pid) {
            return true;
        }
        thread::sleep(Duration::from_millis(50));
    }
    !is_pid_alive(pid)
}

fn read_pid_file(path: &Path) -> Option<u32> {
    fs::read_to_string(path).ok()?.trim().parse::<u32>().ok()
}

fn remove_pid_if_matches(path: &Path, expected_pid: u32) {
    if read_pid_file(path) == Some(expected_pid) {
        let _ = fs::remove_file(path);
    }
}

fn stop_playback(emit_state: Option<&str>, session_id: u64) -> bool {
    let stopped_stream = stop_audio_streamer();
    let stopped_audio = kill_pid_file(&afplay_pid_path(), false).is_some() || stopped_stream;
    let reader_path = reader_pid_path();
    let mut stopped_reader = false;
    if let Some(rpid) = read_pid_file(&reader_path) {
        if rpid != std::process::id() {
            // Give reader a short window to exit cleanly and unlink any prefetched WAV.
            wait_pid_exit(rpid, 200);
            if kill_pid_file(&reader_path, true).is_some() {
                stopped_reader = true;
            }
        }
    }
    if let Some(st) = emit_state {
        write_live_state(st, "", "", 1.0, 0, 0, 0, session_id, "");
    }
    stopped_audio || stopped_reader
}

fn cleanup_pending(pending: Option<thread::JoinHandle<Result<SynthResult, String>>>) {
    if let Some(handle) = pending {
        if let Ok(Ok(next_synth)) = handle.join() {
            let _ = fs::remove_file(Path::new(&next_synth.wav_path));
        }
    }
}

fn stop_daemon() {
    stop_playback(Some("idle"), 0);
    if let Some(pid) = kill_pid_file(&daemon_pid_path(), false) {
        if !wait_pid_exit(pid, 2500) {
            let _ = Command::new("kill")
                .args(["-KILL", &pid.to_string()])
                .stdout(Stdio::null())
                .stderr(Stdio::null())
                .status();
            let _ = wait_pid_exit(pid, 1000);
        }
    }
    let _ = fs::remove_file(sock_path());
    let _ = fs::remove_file(daemon_lock_path());
}

fn sanitize_field(s: &str) -> String {
    s.replace(['\t', '\n', '\r'], " ")
}

fn clean_text(raw: &str) -> String {
    let mut out = String::with_capacity(raw.len());
    let mut prev_space = true;
    for ch in raw.chars() {
        if ch.is_control() && !ch.is_whitespace() {
            continue;
        }
        if ch.is_whitespace() {
            if !prev_space {
                out.push(' ');
                prev_space = true;
            }
        } else {
            out.push(ch);
            prev_space = false;
        }
    }
    out.trim().to_string()
}

#[derive(Debug, Clone, PartialEq, Eq)]
struct TextChunk {
    text: String,
    word_start: usize,
    word_end: usize,
    char_start: usize,
    char_end: usize,
    is_sentence_end: bool,
}

fn is_sentence_boundary(word: &str) -> bool {
    let trimmed = word.trim_end_matches(['"', '\'', '”', '„', '»', '«', ')', ']']);
    if trimmed.ends_with('!') || trimmed.ends_with('?') || trimmed.ends_with('…') {
        return true;
    }
    if !trimmed.ends_with('.') {
        return false;
    }
    let stem = &trimmed[..trimmed.len() - 1];
    // Do not split mid-sentence on German ordinals ("26.", "1.") or common short abbreviations.
    if !stem.is_empty() && stem.len() <= 2 && stem.bytes().all(|b| b.is_ascii_digit()) {
        return false;
    }
    let lower = stem.to_ascii_lowercase();
    !matches!(
        lower.as_str(),
        "z" | "b" | "ca" | "bzw" | "nr" | "dr" | "prof" | "str" | "mio" | "mrd"
            | "usw" | "etc" | "ggf" | "vgl" | "abs" | "art" | "inkl" | "zzgl"
            | "st" | "mr" | "mrs" | "ms" | "vs"
    )
}

fn is_clause_boundary(word: &str) -> bool {
    let trimmed = word.trim_end_matches(['"', '\'', '”', '„', '»', '«', ')', ']']);
    trimmed.ends_with(',') || trimmed.ends_with(';') || trimmed.ends_with(':')
}

fn chunk_sentences(
    text: &str,
    max_chars: usize,
    start_word: usize,
    start_offset: usize,
    fast_first_chunk: bool,
) -> Vec<TextChunk> {
    let mut words: Vec<(&str, usize, usize)> = Vec::new();
    let mut char_cursor = 0usize;
    for (idx, word) in text.split_whitespace().enumerate() {
        if idx > 0 {
            char_cursor += 1;
        }
        let w_len = word.chars().count();
        words.push((word, char_cursor, char_cursor + w_len));
        char_cursor += w_len;
    }

    let first_idx = if start_word > 0 {
        start_word
    } else if start_offset > 0 {
        words
            .iter()
            .position(|&(_, _, c_end)| c_end > start_offset)
            .unwrap_or(words.len())
    } else {
        0
    };

    if first_idx >= words.len() {
        return Vec::new();
    }

    let mut chunks = Vec::new();
    let mut cur_words: Vec<(usize, &str, usize, usize)> = Vec::new();
    let mut current_chars = 0usize;
    let total_words = words.len();

    let flush_words = |buf: &mut Vec<(usize, &str, usize, usize)>, is_se: bool, out: &mut Vec<TextChunk>| {
        if buf.is_empty() {
            return;
        }
        let text = buf.iter().map(|w| w.1).collect::<Vec<_>>().join(" ");
        let word_start = buf[0].0;
        let word_end = buf[buf.len() - 1].0 + 1;
        let char_start = buf[0].2;
        let char_end = buf[buf.len() - 1].3;
        out.push(TextChunk {
            text,
            word_start,
            word_end,
            char_start,
            char_end,
            is_sentence_end: is_se,
        });
        buf.clear();
    };

    for (w_idx, &(word, c_start, c_end)) in words.iter().enumerate().skip(first_idx) {
        let w_chars = c_end - c_start;
        if current_chars > 0 && current_chars + 1 + w_chars > max_chars {
            // Prefer breaking at the last clause boundary (, ; :) >= 80 chars instead of mid-phrase.
            let mut split_at: Option<usize> = None;
            let mut acc_c = 0usize;
            for (bi, &(_, bw, bcs, bce)) in cur_words.iter().enumerate() {
                if bi > 0 {
                    acc_c += 1;
                }
                acc_c += bce - bcs;
                if is_clause_boundary(bw) && acc_c >= 80 && bi + 1 < cur_words.len() {
                    split_at = Some(bi + 1);
                }
            }
            if let Some(pos) = split_at {
                let mut prefix: Vec<_> = cur_words.drain(..pos).collect();
                flush_words(&mut prefix, false, &mut chunks);
                current_chars = cur_words
                    .iter()
                    .enumerate()
                    .map(|(i, &(_, _, bcs, bce))| (if i > 0 { 1 } else { 0 }) + (bce - bcs))
                    .sum();
            } else {
                flush_words(&mut cur_words, false, &mut chunks);
                current_chars = 0;
            }
        }
        if current_chars > 0 {
            current_chars += 1;
        }
        cur_words.push((w_idx, word, c_start, c_end));
        current_chars += w_chars;

        let remaining_words = total_words.saturating_sub(w_idx + 1);
        if is_sentence_boundary(word) && current_chars >= 18 {
            flush_words(&mut cur_words, true, &mut chunks);
            current_chars = 0;
        } else if fast_first_chunk
            && chunks.is_empty()
            && remaining_words >= 3
            && is_clause_boundary(word)
            && current_chars >= 45
        {
            // Adaptive Chunk-0 split ONLY at real clause punctuation (, ; :) so phrases are never
            // chopped mid-breath; playback inserts a soft clause pause rather than swallowing it.
            flush_words(&mut cur_words, false, &mut chunks);
            current_chars = 0;
        }
    }
    if !cur_words.is_empty() {
        let ends_sentence = cur_words
            .last()
            .is_some_and(|&(_, w, _, _)| is_sentence_boundary(w));
        flush_words(&mut cur_words, ends_sentence, &mut chunks);
    }
    chunks
}

fn daemon_paths() -> (PathBuf, PathBuf, Option<PathBuf>) {
    let project_dir = env::var("KITTEN_READER_HOME")
        .map(PathBuf::from)
        .unwrap_or_else(|_| PathBuf::from(env!("CARGO_MANIFEST_DIR")));

    let resources_dir = env::current_exe()
        .ok()
        .and_then(|p| p.parent().and_then(|d| d.parent()).map(|c| c.join("Resources")));

    let py = resources_dir
        .as_ref()
        .map(|r| r.join("runtime/bin/python"))
        .filter(|p| p.exists())
        .unwrap_or_else(|| project_dir.join(".venv-onnx/bin/python"));

    let srv = resources_dir
        .as_ref()
        .map(|r| r.join("daemon/tts_server.py"))
        .filter(|p| p.exists())
        .unwrap_or_else(|| project_dir.join("daemon/tts_server.py"));

    let nano_dir = resources_dir
        .as_ref()
        .map(|r| r.join("models/nano"))
        .filter(|p| p.join("config.json").exists())
        .or_else(|| {
            let p = project_dir.join("assets/models/nano");
            p.join("config.json").exists().then_some(p)
        });

    (py, srv, nano_dir)
}

fn try_acquire_lock(lock_path: &Path) -> bool {
    if let Ok(meta) = fs::metadata(lock_path) {
        if let Ok(modified) = meta.modified() {
            if SystemTime::now()
                .duration_since(modified)
                .unwrap_or_default()
                > Duration::from_secs(60)
            {
                let _ = fs::remove_file(lock_path);
            }
        }
    }
    OpenOptions::new()
        .write(true)
        .create_new(true)
        .open(lock_path)
        .and_then(|mut f| write!(f, "{}", std::process::id()))
        .is_ok()
}

fn ensure_daemon() -> Result<(), String> {
    let sock = sock_path();
    if UnixStream::connect(&sock).is_ok() {
        return Ok(());
    }

    let dir = state_dir();
    fs::create_dir_all(&dir).map_err(|e| format!("create_dir_all: {e}"))?;

    let lock_path = daemon_lock_path();
    let existing_alive = read_pid_file(&daemon_pid_path()).is_some_and(is_pid_alive);
    let acquired = !existing_alive && try_acquire_lock(&lock_path);

    if acquired {
        let (py, srv, nano_dir) = daemon_paths();
        if !py.exists() || !srv.exists() {
            let _ = fs::remove_file(&lock_path);
            return Err(format!(
                "Daemon nicht gefunden ({} / {})",
                py.display(),
                srv.display()
            ));
        }

        let log_path = dir.join("daemon.log");
        let log_file = OpenOptions::new()
            .create(true)
            .append(true)
            .open(&log_path)
            .map_err(|e| {
                let _ = fs::remove_file(&lock_path);
                format!("open log: {e}")
            })?;
        let log_err = log_file.try_clone().map_err(|e| {
            let _ = fs::remove_file(&lock_path);
            format!("clone log: {e}")
        })?;

        let mut cmd = Command::new(&py);
        cmd.arg("-B")
            .arg(&srv)
            .env("PYTHONDONTWRITEBYTECODE", "1")
            .stdin(Stdio::null())
            .stdout(Stdio::from(log_file))
            .stderr(Stdio::from(log_err));
        if let Some(nd) = nano_dir {
            cmd.env("KITTEN_BUNDLED_NANO_DIR", nd);
        }
        if let Err(e) = cmd.spawn() {
            let _ = fs::remove_file(&lock_path);
            return Err(format!("Daemon-Start fehlgeschlagen: {e}"));
        }
    }

    for _ in 0..200 {
        if UnixStream::connect(&sock).is_ok() {
            if acquired {
                let _ = fs::remove_file(&lock_path);
            }
            return Ok(());
        }
        thread::sleep(Duration::from_millis(100));
    }

    if acquired {
        let _ = fs::remove_file(&lock_path);
    }
    Err("Timeout beim Warten auf TTS-Daemon (siehe ~/.kitten-reader/daemon.log)".to_string())
}

fn send_daemon_request(req: &str) -> Result<String, String> {
    let mut stream = UnixStream::connect(sock_path()).map_err(|e| format!("connect: {e}"))?;
    stream
        .write_all(req.as_bytes())
        .map_err(|e| format!("write: {e}"))?;
    stream.flush().ok();

    let mut reader = BufReader::new(stream);
    let mut line = String::new();
    reader
        .read_line(&mut line)
        .map_err(|e| format!("read: {e}"))?;

    let trimmed = line.trim_end_matches(['\r', '\n']);
    if let Some(val) = trimmed.strip_prefix("OK\t") {
        Ok(val.to_string())
    } else if let Some(err) = trimmed.strip_prefix("ERR\t") {
        Err(err.to_string())
    } else {
        Err(format!("Unerwartete Daemon-Antwort: {trimmed}"))
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
struct SynthResult {
    wav_path: String,
    duration_ms: u64,
    word_ends_ms: Vec<u64>,
}

fn parse_synth_response(val: &str) -> Result<SynthResult, String> {
    let mut parts = val.splitn(3, '\t');
    let wav_path = parts.next().unwrap_or("").trim();
    if wav_path.is_empty() {
        return Err("Leerer WAV-Pfad vom Daemon".to_string());
    }
    let duration_ms = parts
        .next()
        .and_then(|s| s.trim().parse::<u64>().ok())
        .filter(|&ms| ms > 0)
        .unwrap_or(1500);
    let word_ends_ms = parts
        .next()
        .map(parse_word_ends_csv)
        .unwrap_or_default();
    Ok(SynthResult {
        wav_path: wav_path.to_string(),
        duration_ms,
        word_ends_ms,
    })
}

#[allow(clippy::too_many_arguments)]
fn synthesize(
    model: &str,
    text: &str,
    voice: &str,
    lang: &str,
    speed: f32,
    ref_audio: &str,
    ref_text: &str,
    normalize_model: bool,
    quality: &str,
) -> Result<SynthResult, String> {
    let norm_flag = if normalize_model { 1 } else { 0 };
    let req = format!(
        "SYNTH\t{}\t{}\t{}\t{speed}\t{}\t{}\t{norm_flag}\t{}\t{}\n",
        sanitize_field(model),
        sanitize_field(voice),
        sanitize_field(lang),
        sanitize_field(ref_audio),
        sanitize_field(ref_text),
        sanitize_field(quality),
        sanitize_field(text),
    );
    let val = send_daemon_request(&req)?;
    parse_synth_response(&val)
}

struct PcmStreamResult {
    sample_rate: u32,
    pcm_bytes: Vec<u8>,
    duration_ms: u64,
    word_ends_ms: Vec<u64>,
}

fn read_exact_bytes<R: Read>(r: &mut R, len: usize) -> Result<Vec<u8>, String> {
    let mut buf = vec![0u8; len];
    r.read_exact(&mut buf).map_err(|e| format!("read_exact: {e}"))?;
    Ok(buf)
}

#[allow(clippy::too_many_arguments)]
fn synthesize_pcm_buffered(
    model: &str,
    text: &str,
    voice: &str,
    lang: &str,
    speed: f32,
    ref_audio: &str,
    ref_text: &str,
    normalize_model: bool,
    quality: &str,
) -> Result<PcmStreamResult, String> {
    let mut stream = UnixStream::connect(sock_path()).map_err(|e| format!("connect: {e}"))?;
    let norm_flag = if normalize_model { 1 } else { 0 };
    let req = format!(
        "SYNTH_STREAM\t{}\t{}\t{}\t{speed}\t{}\t{}\t0\t{norm_flag}\t{}\t{}\n",
        sanitize_field(model),
        sanitize_field(voice),
        sanitize_field(lang),
        sanitize_field(ref_audio),
        sanitize_field(ref_text),
        sanitize_field(quality),
        sanitize_field(text),
    );
    stream.write_all(req.as_bytes()).map_err(|e| format!("write: {e}"))?;
    stream.flush().ok();

    let mut reader = BufReader::new(stream);
    let mut hdr = String::new();
    reader.read_line(&mut hdr).map_err(|e| format!("read hdr: {e}"))?;
    let htrim = hdr.trim_end_matches(['\r', '\n']);
    if let Some(err) = htrim.strip_prefix("ERR\t") {
        return Err(err.to_string());
    }
    let sr: u32 = htrim
        .strip_prefix("STREAM\t")
        .and_then(|s| s.split('\t').next())
        .and_then(|s| s.parse().ok())
        .unwrap_or(24000);

    let mut pcm = Vec::new();
    let mut total_ms = 0u64;
    let mut word_ends_ms: Vec<u64> = Vec::new();
    loop {
        let mut line = String::new();
        reader.read_line(&mut line).map_err(|e| format!("read chunk hdr: {e}"))?;
        let t = line.trim_end_matches(['\r', '\n']);
        if t.is_empty() || t == "END" {
            break;
        }
        if let Some(err) = t.strip_prefix("ERR\t") {
            return Err(err.to_string());
        }
        if let Some(rest) = t.strip_prefix("CHUNK\t") {
            let mut p = rest.split('\t');
            let blen: usize = p.next().and_then(|s| s.parse().ok()).unwrap_or(0);
            let dur_ms: u64 = p.next().and_then(|s| s.parse().ok()).unwrap_or(0);
            let _is_fin: u8 = p.next().and_then(|s| s.parse().ok()).unwrap_or(1);
            if let Some(csv) = p.next() {
                let parsed = parse_word_ends_csv(csv);
                if !parsed.is_empty() {
                    word_ends_ms = parsed;
                }
            }
            if blen > 0 {
                let bytes = read_exact_bytes(&mut reader, blen)?;
                pcm.extend_from_slice(&bytes);
                total_ms = total_ms.saturating_add(dur_ms);
            }
        }
    }
    Ok(PcmStreamResult {
        sample_rate: sr,
        pcm_bytes: pcm,
        duration_ms: total_ms.max(1),
        word_ends_ms,
    })
}

fn send_audio_cmd(stream: &mut UnixStream, reader: &mut BufReader<UnixStream>, cmd: &str) -> Result<String, String> {
    stream.write_all(cmd.as_bytes()).map_err(|e| format!("audio write: {e}"))?;
    stream.flush().ok();
    let mut resp = String::new();
    reader.read_line(&mut resp).map_err(|e| format!("audio read: {e}"))?;
    Ok(resp.trim_end_matches(['\r', '\n']).to_string())
}

struct GaplessAudioConn {
    write: UnixStream,
    read: BufReader<UnixStream>,
    sample_rate: u32,
    rate: f32,
    queued_buffers: usize,
}

impl GaplessAudioConn {
    fn open(sr: u32, rate: f32) -> Result<Option<Self>, String> {
        let mut a_write = UnixStream::connect(audio_sock_path()).map_err(|e| format!("audio connect: {e}"))?;
        let a_read_clone = a_write.try_clone().map_err(|e| format!("audio clone: {e}"))?;
        let mut a_read = BufReader::new(a_read_clone);
        let open_cmd = format!("OPEN\t{sr}\t{rate:.2}\n");
        if send_audio_cmd(&mut a_write, &mut a_read, &open_cmd)? != "OK" {
            return Ok(None);
        }
        Ok(Some(Self {
            write: a_write,
            read: a_read,
            sample_rate: sr,
            rate,
            queued_buffers: 0,
        }))
    }

    fn push_pcm(&mut self, pcm_bytes: &[u8]) -> Result<bool, String> {
        if pcm_bytes.is_empty() {
            return Ok(true);
        }
        let pcm_hdr = format!("PCM\t{}\n", pcm_bytes.len());
        self.write.write_all(pcm_hdr.as_bytes()).map_err(|e| format!("pcm hdr: {e}"))?;
        self.write.write_all(pcm_bytes).map_err(|e| format!("pcm body: {e}"))?;
        self.write.flush().ok();
        let mut resp = String::new();
        self.read.read_line(&mut resp).map_err(|e| format!("pcm ack: {e}"))?;
        if !resp.starts_with("OK") {
            return Ok(false);
        }
        self.queued_buffers += 1;
        Ok(true)
    }

    fn wait_prev(&mut self) -> Result<bool, String> {
        if self.queued_buffers <= 1 {
            return Ok(true);
        }
        let resp = send_audio_cmd(&mut self.write, &mut self.read, "WAIT_PREV\n")?;
        if resp == "OK" {
            self.queued_buffers = 1;
            Ok(true)
        } else {
            Ok(false)
        }
    }

    fn drain(mut self) -> Result<bool, String> {
        if self.queued_buffers == 0 {
            return Ok(true);
        }
        let resp = send_audio_cmd(&mut self.write, &mut self.read, "DRAIN\n")?;
        Ok(resp == "OK")
    }
}

fn play_pcm_buffered<F: FnOnce()>(pcm: &PcmStreamResult, rate: f32, on_scheduled: F) -> Result<bool, String> {
    if pcm.pcm_bytes.is_empty() {
        return Ok(true);
    }
    let mut a_write = UnixStream::connect(audio_sock_path()).map_err(|e| format!("audio connect: {e}"))?;
    let a_read_clone = a_write.try_clone().map_err(|e| format!("audio clone: {e}"))?;
    let mut a_read = BufReader::new(a_read_clone);

    let open_cmd = format!("OPEN\t{}\t{rate:.2}\n", pcm.sample_rate);
    if send_audio_cmd(&mut a_write, &mut a_read, &open_cmd)? != "OK" {
        return Ok(false);
    }
    let pcm_hdr = format!("PCM\t{}\n", pcm.pcm_bytes.len());
    a_write.write_all(pcm_hdr.as_bytes()).map_err(|e| format!("pcm hdr: {e}"))?;
    a_write.write_all(&pcm.pcm_bytes).map_err(|e| format!("pcm body: {e}"))?;
    a_write.flush().ok();
    let mut resp = String::new();
    a_read.read_line(&mut resp).map_err(|e| format!("pcm ack: {e}"))?;
    if !resp.starts_with("OK") {
        return Ok(false);
    }
    // Emit speaking state the exact millisecond AVAudioPlayerNode confirmed buffer scheduling.
    on_scheduled();
    let drain = send_audio_cmd(&mut a_write, &mut a_read, "DRAIN\n")?;
    Ok(drain == "OK")
}

fn list_voices(model: &str) -> Result<String, String> {
    let req = format!("VOICES\t{}\n", sanitize_field(model));
    send_daemon_request(&req)
}

fn unload_model(model: &str) {
    if UnixStream::connect(sock_path()).is_ok() {
        let req = format!("UNLOAD\t{}\n", sanitize_field(model));
        let _ = send_daemon_request(&req);
    }
}

fn engine_command(cmd: &str) -> Result<String, String> {
    send_daemon_request(&format!("{cmd}\n"))
}

fn sleep_interruptible(total_ms: u64, expected_reader_pid: u32) -> bool {
    if total_ms == 0 {
        return true;
    }
    let mut elapsed = 0u64;
    while elapsed < total_ms {
        if read_pid_file(&reader_pid_path()) != Some(expected_reader_pid) {
            return false;
        }
        let step = (total_ms - elapsed).min(25);
        thread::sleep(Duration::from_millis(step));
        elapsed += step;
    }
    read_pid_file(&reader_pid_path()) == Some(expected_reader_pid)
}

struct WavPcm {
    sample_rate: u32,
    channels: u16,
    bits_per_sample: u16,
    data: Vec<u8>,
}

fn read_pcm_wav(path: &Path) -> Result<WavPcm, String> {
    let bytes = fs::read(path).map_err(|e| format!("WAV lesen ({}): {e}", path.display()))?;
    if bytes.len() < 44 || &bytes[0..4] != b"RIFF" || &bytes[8..12] != b"WAVE" {
        return Err("Ungültige WAV-Datei".to_string());
    }
    let mut pos = 12usize;
    let mut channels = 1u16;
    let mut sample_rate = 24000u32;
    let mut bits_per_sample = 16u16;
    let mut data: Option<Vec<u8>> = None;
    while pos + 8 <= bytes.len() {
        let cid = &bytes[pos..pos + 4];
        let clen = u32::from_le_bytes([bytes[pos + 4], bytes[pos + 5], bytes[pos + 6], bytes[pos + 7]]) as usize;
        let body_start = pos + 8;
        let body_end = body_start.saturating_add(clen).min(bytes.len());
        if cid == b"fmt " && body_end - body_start >= 16 {
            channels = u16::from_le_bytes([bytes[body_start + 2], bytes[body_start + 3]]);
            sample_rate = u32::from_le_bytes([
                bytes[body_start + 4],
                bytes[body_start + 5],
                bytes[body_start + 6],
                bytes[body_start + 7],
            ]);
            bits_per_sample = u16::from_le_bytes([bytes[body_start + 14], bytes[body_start + 15]]);
        } else if cid == b"data" {
            data = Some(bytes[body_start..body_end].to_vec());
        }
        pos = body_end + (clen % 2);
    }
    let pcm = data.ok_or_else(|| "WAV enthält keinen data-Block".to_string())?;
    Ok(WavPcm {
        sample_rate,
        channels,
        bits_per_sample,
        data: pcm,
    })
}

fn write_stitched_wav(
    out_path: &Path,
    parts: &[WavPcm],
    pause_after: &[bool],
    pause_ms: u64,
) -> Result<(), String> {
    let first = parts.first().ok_or_else(|| "Keine Audiodaten zum Export".to_string())?;
    let sr = first.sample_rate.max(8000);
    let ch = first.channels.max(1);
    let bps = first.bits_per_sample.max(8);
    let block_align = ch * (bps / 8);
    let byte_rate = sr * u32::from(block_align);
    let silence_frames = ((u64::from(sr) * pause_ms) / 1000) as usize;
    let silence_bytes = silence_frames * usize::from(block_align);

    let pause_count = (0..parts.len().saturating_sub(1))
        .filter(|&idx| pause_after.get(idx).copied().unwrap_or(true))
        .count();
    let total_data: usize = parts.iter().map(|p| p.data.len()).sum::<usize>() + silence_bytes * pause_count;
    let data_size_u32 = u32::try_from(total_data).map_err(|_| "Export-Audio zu groß für WAV (>4 GB)".to_string())?;
    let riff_size = data_size_u32.saturating_add(36);

    let mut buf = Vec::with_capacity(44 + total_data);
    buf.extend_from_slice(b"RIFF");
    buf.extend_from_slice(&riff_size.to_le_bytes());
    buf.extend_from_slice(b"WAVEfmt ");
    buf.extend_from_slice(&16u32.to_le_bytes());
    buf.extend_from_slice(&1u16.to_le_bytes()); // PCM
    buf.extend_from_slice(&ch.to_le_bytes());
    buf.extend_from_slice(&sr.to_le_bytes());
    buf.extend_from_slice(&byte_rate.to_le_bytes());
    buf.extend_from_slice(&block_align.to_le_bytes());
    buf.extend_from_slice(&bps.to_le_bytes());
    buf.extend_from_slice(b"data");
    buf.extend_from_slice(&data_size_u32.to_le_bytes());
    for (idx, part) in parts.iter().enumerate() {
        buf.extend_from_slice(&part.data);
        if idx + 1 < parts.len() && silence_bytes > 0 && pause_after.get(idx).copied().unwrap_or(true) {
            buf.resize(buf.len() + silence_bytes, 0);
        }
    }
    fs::write(out_path, buf).map_err(|e| format!("WAV schreiben ({}): {e}", out_path.display()))
}

#[derive(Clone, Copy)]
struct Biquad {
    b0: f64,
    b1: f64,
    b2: f64,
    a1: f64,
    a2: f64,
    z1: f64,
    z2: f64,
}

impl Biquad {
    fn k_weight_high_shelf(sr: f64) -> Self {
        // ITU-R BS.1770-4 Stage 1: +4 dB acoustic head-model high-shelf @ 1681.97 Hz
        let f0 = 1681.974450955533_f64;
        let g = 3.999843853973347_f64;
        let q = 0.7071752369554196_f64;
        let k = (PI * f0 / sr).tan();
        let vh = 10.0_f64.powf(g / 20.0);
        let vb = vh.powf(0.4996667741545416);
        let a0 = 1.0 + k / q + k * k;
        Self {
            b0: (vh + vb * k / q + k * k) / a0,
            b1: 2.0 * (k * k - vh) / a0,
            b2: (vh - vb * k / q + k * k) / a0,
            a1: 2.0 * (k * k - 1.0) / a0,
            a2: (1.0 - k / q + k * k) / a0,
            z1: 0.0,
            z2: 0.0,
        }
    }

    fn k_weight_high_pass(sr: f64) -> Self {
        // ITU-R BS.1770-4 Stage 2: RLB high-pass @ 38.14 Hz
        let f0 = 38.13547087602444_f64;
        let q = 0.5003270373238773_f64;
        let k = (PI * f0 / sr).tan();
        let a0 = 1.0 + k / q + k * k;
        Self {
            b0: 1.0 / a0,
            b1: -2.0 / a0,
            b2: 1.0 / a0,
            a1: 2.0 * (k * k - 1.0) / a0,
            a2: (1.0 - k / q + k * k) / a0,
            z1: 0.0,
            z2: 0.0,
        }
    }

    #[inline(always)]
    fn process(&mut self, x: f64) -> f64 {
        let y = self.b0 * x + self.z1;
        self.z1 = self.b1 * x - self.a1 * y + self.z2;
        self.z2 = self.b2 * x - self.a2 * y;
        y
    }
}

struct WavHeader {
    sample_rate: u32,
    channels: u16,
    bits_per_sample: u16,
    is_float: bool,
    data_offset: u64,
    total_frames: u64,
}

fn read_wav_header(file: &mut File) -> Result<WavHeader, String> {
    let file_len = file
        .metadata()
        .map_err(|e| format!("WAV metadata: {e}"))?
        .len();
    file.seek(SeekFrom::Start(0))
        .map_err(|e| format!("WAV seek: {e}"))?;
    let mut riff = [0u8; 12];
    file.read_exact(&mut riff)
        .map_err(|_| "Ungültige WAV-Datei (Header zu kurz)".to_string())?;
    if &riff[0..4] != b"RIFF" || &riff[8..12] != b"WAVE" {
        return Err("Ungültige WAV-Datei (kein RIFF/WAVE)".to_string());
    }

    let mut channels = 0u16;
    let mut sample_rate = 0u32;
    let mut bits_per_sample = 0u16;
    let mut is_float = false;
    let mut data_offset: Option<u64> = None;
    let mut data_size = 0u64;

    let mut hdr = [0u8; 8];
    while file.read_exact(&mut hdr).is_ok() {
        let cid = &hdr[0..4];
        let clen = u32::from_le_bytes([hdr[4], hdr[5], hdr[6], hdr[7]]) as u64;
        let body_pos = file
            .stream_position()
            .map_err(|e| format!("WAV pos: {e}"))?;
        if cid == b"fmt " && clen >= 16 {
            let to_read = clen.min(64) as usize;
            let mut fmt = vec![0u8; to_read];
            file.read_exact(&mut fmt)
                .map_err(|e| format!("WAV fmt lesen: {e}"))?;
            let mut audio_fmt = u16::from_le_bytes([fmt[0], fmt[1]]);
            channels = u16::from_le_bytes([fmt[2], fmt[3]]);
            sample_rate = u32::from_le_bytes([fmt[4], fmt[5], fmt[6], fmt[7]]);
            bits_per_sample = u16::from_le_bytes([fmt[14], fmt[15]]);
            if audio_fmt == 0xFFFE && to_read >= 26 {
                audio_fmt = u16::from_le_bytes([fmt[24], fmt[25]]);
            }
            is_float = audio_fmt == 3;
            if audio_fmt != 1 && audio_fmt != 3 {
                return Err(format!("Nicht unterstütztes WAV-Format: {audio_fmt}"));
            }
            let next_pos = body_pos + clen + (clen % 2);
            file.seek(SeekFrom::Start(next_pos))
                .map_err(|e| format!("WAV seek: {e}"))?;
        } else if cid == b"data" {
            data_offset = Some(body_pos);
            data_size = clen.min(file_len.saturating_sub(body_pos));
            break;
        } else {
            let next_pos = body_pos.saturating_add(clen).saturating_add(clen % 2);
            if next_pos >= file_len {
                break;
            }
            file.seek(SeekFrom::Start(next_pos))
                .map_err(|e| format!("WAV skip: {e}"))?;
        }
    }

    let data_offset = data_offset.ok_or_else(|| "WAV enthält keinen data-Block".to_string())?;
    if channels == 0 || sample_rate == 0 {
        return Err("WAV enthält keinen gültigen fmt-Block".to_string());
    }
    let valid_bps = if is_float {
        bits_per_sample == 32
    } else {
        bits_per_sample == 16 || bits_per_sample == 24
    };
    if !valid_bps {
        return Err(format!(
            "Nicht unterstützte WAV-Bittiefe: {bits_per_sample}-bit (float={is_float})"
        ));
    }
    let frame_bytes = u64::from(channels) * u64::from(bits_per_sample / 8);
    let total_frames = data_size / frame_bytes;
    Ok(WavHeader {
        sample_rate,
        channels,
        bits_per_sample,
        is_float,
        data_offset,
        total_frames,
    })
}

#[inline(always)]
fn decode_wav_sample(bytes: &[u8], bps: u16, is_float: bool) -> f64 {
    if is_float {
        f64::from(f32::from_le_bytes([bytes[0], bytes[1], bytes[2], bytes[3]]))
    } else if bps == 16 {
        f64::from(i16::from_le_bytes([bytes[0], bytes[1]])) / 32768.0
    } else {
        let raw = (i32::from(bytes[0])
            | (i32::from(bytes[1]) << 8)
            | (i32::from(bytes[2]) << 16))
            << 8;
        f64::from(raw >> 8) / 8_388_608.0
    }
}

#[derive(Debug, Clone)]
struct PostprocessStats {
    sample_rate: u32,
    bits: u16,
    measured_lufs: Option<f64>,
    applied_gain_db: f64,
}

fn postprocess_wav_streaming(
    in_path: &Path,
    out_path: &Path,
    bits: u16,
    target_lufs: Option<f64>,
) -> Result<PostprocessStats, String> {
    let mut in_file = File::open(in_path)
        .map_err(|e| format!("WAV öffnen ({}): {e}", in_path.display()))?;
    let hdr = read_wav_header(&mut in_file)?;
    let out_bits: u16 = if bits == 24 { 24 } else { 16 };
    let sr = hdr.sample_rate;
    let ch = usize::from(hdr.channels);
    let in_sample_bytes = usize::from(hdr.bits_per_sample / 8);
    let in_frame_bytes = ch * in_sample_bytes;

    const CHUNK_FRAMES: usize = 16_384;
    let mut raw_buf = vec![0u8; CHUNK_FRAMES * in_frame_bytes];

    let mut measured_lufs: Option<f64> = None;
    let mut applied_gain_db = 0.0_f64;
    let mut gain_lin = 1.0_f64;
    let mut max_abs = 0.0_f64;

    // Pass 1: exact streaming ITU-R BS.1770-4 K-weighting + 400 ms / 100 ms gated loudness.
    let hop = ((f64::from(sr)) * 0.1).round().max(1.0) as usize;
    if let Some(target) = target_lufs {
        if hdr.total_frames >= (4 * hop) as u64 {
            in_file
                .seek(SeekFrom::Start(hdr.data_offset))
                .map_err(|e| format!("WAV seek: {e}"))?;
            let mut reader = BufReader::with_capacity(64 * 1024, &mut in_file);
            let mut s1 = Biquad::k_weight_high_shelf(f64::from(sr));
            let mut s2 = Biquad::k_weight_high_pass(f64::from(sr));
            let mut sub_energies: Vec<f64> =
                Vec::with_capacity((hdr.total_frames as usize / hop).saturating_add(1));
            let mut acc_sq = 0.0_f64;
            let mut acc_n = 0usize;
            let inv_ch = 1.0 / (ch as f64);

            let mut frames_left = hdr.total_frames;
            while frames_left > 0 {
                let take = (frames_left as usize).min(CHUNK_FRAMES);
                let byte_len = take * in_frame_bytes;
                reader
                    .read_exact(&mut raw_buf[..byte_len])
                    .map_err(|e| format!("WAV lesen: {e}"))?;
                frames_left -= take as u64;

                for frame in raw_buf[..byte_len].chunks_exact(in_frame_bytes) {
                    let mono = if ch == 1 {
                        let v = decode_wav_sample(frame, hdr.bits_per_sample, hdr.is_float);
                        let av = v.abs();
                        if av > max_abs {
                            max_abs = av;
                        }
                        v
                    } else {
                        let mut sum = 0.0_f64;
                        for c in 0..ch {
                            let off = c * in_sample_bytes;
                            let v = decode_wav_sample(
                                &frame[off..off + in_sample_bytes],
                                hdr.bits_per_sample,
                                hdr.is_float,
                            );
                            let av = v.abs();
                            if av > max_abs {
                                max_abs = av;
                            }
                            sum += v;
                        }
                        sum * inv_ch
                    };
                    let y = s2.process(s1.process(mono));
                    acc_sq += y * y;
                    acc_n += 1;
                    if acc_n == hop {
                        sub_energies.push(acc_sq);
                        acc_sq = 0.0;
                        acc_n = 0;
                    }
                }
            }

            if sub_energies.len() >= 4 {
                let block_len = (4 * hop) as f64;
                let abs_thr = 10.0_f64.powf((-70.0 + 0.691) / 10.0);
                let mut gated: Vec<f64> = Vec::with_capacity(sub_energies.len() - 3);
                let mut sum_abs = 0.0_f64;
                for w in sub_energies.windows(4) {
                    let ms = (w[0] + w[1] + w[2] + w[3]) / block_len;
                    if ms > abs_thr {
                        gated.push(ms);
                        sum_abs += ms;
                    }
                }
                if !gated.is_empty() {
                    let mean_abs = sum_abs / (gated.len() as f64);
                    let rel_lufs = -0.691 + 10.0 * mean_abs.max(1e-12).log10();
                    let rel_thr = 10.0_f64.powf(((rel_lufs - 10.0) + 0.691) / 10.0);
                    let mut sum_rel = 0.0_f64;
                    let mut count_rel = 0usize;
                    for &ms in &gated {
                        if ms > rel_thr {
                            sum_rel += ms;
                            count_rel += 1;
                        }
                    }
                    let final_mean = if count_rel > 0 {
                        sum_rel / (count_rel as f64)
                    } else {
                        mean_abs
                    };
                    let lufs = -0.691 + 10.0 * final_mean.max(1e-12).log10();
                    let gain_db = (target - lufs).clamp(-18.0, 18.0);
                    measured_lufs = Some(lufs);
                    applied_gain_db = (gain_db * 100.0).round() / 100.0;
                    gain_lin = 10.0_f64.powf(gain_db / 20.0);
                }
            }
        }
    }

    // Pass 2: streaming gain + smooth -1.0 dBTP soft-knee limiter + 16/24-bit PCM WAV output.
    let ceil = 0.89125_f64;
    let thresh = ceil * 0.85;
    let knee = ceil * 0.15;
    let need_limiter = measured_lufs.is_some() && (max_abs * gain_lin) > ceil;

    let out_sample_bytes = usize::from(out_bits / 8);
    let out_block_align = hdr.channels * (out_bits / 8);
    let out_byte_rate = sr * u32::from(out_block_align);
    let out_data_bytes = hdr
        .total_frames
        .checked_mul(u64::from(out_block_align))
        .and_then(|v| u32::try_from(v).ok())
        .ok_or_else(|| "Export-Audio zu groß für WAV (>4 GB)".to_string())?;
    let riff_size = out_data_bytes.saturating_add(36);

    let same_path = in_path == out_path
        || match (fs::canonicalize(in_path), fs::canonicalize(out_path)) {
            (Ok(a), Ok(b)) => a == b,
            _ => false,
        };
    let dest_path = if same_path {
        out_path.with_extension(format!("pp_{}.wav", std::process::id()))
    } else {
        out_path.to_path_buf()
    };

    let write_res: Result<(), String> = (|| {
        in_file
            .seek(SeekFrom::Start(hdr.data_offset))
            .map_err(|e| format!("WAV seek: {e}"))?;
        let mut reader = BufReader::with_capacity(64 * 1024, &mut in_file);
        let out_file = File::create(&dest_path)
            .map_err(|e| format!("WAV erstellen ({}): {e}", dest_path.display()))?;
        let mut writer = BufWriter::with_capacity(64 * 1024, out_file);

        let mut header = [0u8; 44];
        header[0..4].copy_from_slice(b"RIFF");
        header[4..8].copy_from_slice(&riff_size.to_le_bytes());
        header[8..16].copy_from_slice(b"WAVEfmt ");
        header[16..20].copy_from_slice(&16u32.to_le_bytes());
        header[20..22].copy_from_slice(&1u16.to_le_bytes()); // PCM
        header[22..24].copy_from_slice(&hdr.channels.to_le_bytes());
        header[24..28].copy_from_slice(&sr.to_le_bytes());
        header[28..32].copy_from_slice(&out_byte_rate.to_le_bytes());
        header[32..34].copy_from_slice(&out_block_align.to_le_bytes());
        header[34..36].copy_from_slice(&out_bits.to_le_bytes());
        header[36..40].copy_from_slice(b"data");
        header[40..44].copy_from_slice(&out_data_bytes.to_le_bytes());
        writer
            .write_all(&header)
            .map_err(|e| format!("WAV Header schreiben: {e}"))?;

        let mut out_buf = Vec::with_capacity(CHUNK_FRAMES * ch * out_sample_bytes);
        let mut frames_left = hdr.total_frames;
        while frames_left > 0 {
            let take = (frames_left as usize).min(CHUNK_FRAMES);
            let byte_len = take * in_frame_bytes;
            reader
                .read_exact(&mut raw_buf[..byte_len])
                .map_err(|e| format!("WAV lesen: {e}"))?;
            frames_left -= take as u64;
            out_buf.clear();

            for sample_bytes in raw_buf[..byte_len].chunks_exact(in_sample_bytes) {
                let mut s =
                    decode_wav_sample(sample_bytes, hdr.bits_per_sample, hdr.is_float) * gain_lin;
                if need_limiter {
                    let ab = s.abs();
                    if ab > thresh {
                        s = s.signum() * (thresh + knee * ((ab - thresh) / knee).tanh());
                    }
                }
                s = s.clamp(-0.999, 0.999);
                if out_bits == 24 {
                    let q = (s * 8_388_607.0).round().clamp(-8_388_608.0, 8_388_607.0) as i32;
                    out_buf.push((q & 0xff) as u8);
                    out_buf.push(((q >> 8) & 0xff) as u8);
                    out_buf.push(((q >> 16) & 0xff) as u8);
                } else {
                    let q = (s * 32_767.0).round().clamp(-32_768.0, 32_767.0) as i16;
                    out_buf.extend_from_slice(&q.to_le_bytes());
                }
            }
            writer
                .write_all(&out_buf)
                .map_err(|e| format!("WAV schreiben: {e}"))?;
        }
        writer
            .flush()
            .map_err(|e| format!("WAV flush: {e}"))?;
        Ok(())
    })();

    if let Err(e) = write_res {
        if same_path {
            let _ = fs::remove_file(&dest_path);
        }
        return Err(e);
    }

    drop(in_file);
    if same_path {
        if let Err(e) = fs::rename(&dest_path, out_path) {
            let copy_res = fs::copy(&dest_path, out_path);
            let _ = fs::remove_file(&dest_path);
            copy_res.map_err(|ce| format!("WAV speichern: {e} / {ce}"))?;
        }
    }

    Ok(PostprocessStats {
        sample_rate: sr,
        bits: out_bits,
        measured_lufs: measured_lufs.map(|v| (v * 100.0).round() / 100.0),
        applied_gain_db,
    })
}

fn play_wav(wav_path: &str, rate: Option<f32>, track_pid: bool) -> Result<bool, String> {
    let mut cmd = Command::new("afplay");
    if let Some(r) = rate {
        if (r - 1.0).abs() > 0.02 {
            cmd.args(["-r", &format!("{r:.2}")]);
        }
    }
    let mut child = cmd
        .arg(wav_path)
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .spawn()
        .map_err(|e| format!("afplay start: {e}"))?;

    let child_pid = child.id();
    if track_pid {
        let _ = fs::write(afplay_pid_path(), child_pid.to_string());
    }
    let status = child.wait().map_err(|e| format!("afplay wait: {e}"))?;
    if track_pid {
        remove_pid_if_matches(&afplay_pid_path(), child_pid);
    }
    let _ = fs::remove_file(Path::new(wav_path));
    Ok(status.success())
}

fn read_clipboard() -> String {
    Command::new("pbpaste")
        .output()
        .ok()
        .map(|o| String::from_utf8_lossy(&o.stdout).to_string())
        .unwrap_or_default()
}

fn config_is_kitten2(cfg_path: &Path) -> bool {
    let Ok(raw) = fs::read_to_string(cfg_path) else {
        return false;
    };
    let mut rest = raw.as_str();
    while let Some(pos) = rest.find("\"type\"") {
        let after_key = rest[pos + 6..].trim_start();
        if let Some(after_colon) = after_key.strip_prefix(':') {
            let val = after_colon.trim_start();
            if val.starts_with("\"KITTEN2\"") || val.starts_with("\"kitten2\"") {
                return true;
            }
        }
        rest = &rest[pos + 6..];
    }
    false
}

fn is_flagship_model(model: &str) -> bool {
    let m = model.trim().trim_end_matches('/');
    if m.ends_with("kitten-tts-2") || m.contains("kitten-tts-2/") {
        return true;
    }
    if m.is_empty() {
        return false;
    }
    // Custom local folder model with config.json ("type": "KITTEN2").
    let local_cfg = Path::new(m).join("config.json");
    if local_cfg.is_file() {
        return config_is_kitten2(&local_cfg);
    }
    // Custom HuggingFace repo cached locally ("type": "KITTEN2").
    if let Some((owner, repo)) = m.split_once('/') {
        if !owner.is_empty() && !repo.is_empty() && !repo.contains('/') {
            let home = env::var("HOME").unwrap_or_else(|_| "/tmp".to_string());
            let snaps = PathBuf::from(home)
                .join(".cache/huggingface/hub")
                .join(format!("models--{owner}--{repo}"))
                .join("snapshots");
            if let Ok(entries) = fs::read_dir(snaps) {
                for entry in entries.flatten() {
                    let cfg = entry.path().join("config.json");
                    if cfg.is_file() && config_is_kitten2(&cfg) {
                        return true;
                    }
                }
            }
        }
    }
    false
}

fn model_base_speed(model: &str, flagship: bool) -> f32 {
    if flagship {
        // Ternary (KittenML/kitten-tts-2), Voice Cloning, and custom KITTEN2 models
        // natively speak ~110-119 WPM on German; 1.25x aligns 1.0x UI speed to ~145 WPM.
        return 1.25;
    }
    let m = model.trim().trim_end_matches('/').to_lowercase();
    if m.ends_with("kitten-tts-2-mini") || m.contains("kitten-tts-2-mini/") {
        // Mini natively speaks ~161 WPM at 1.0x; 0.90x aligns 1.0x UI speed to ~145 WPM.
        return 0.90;
    }
    1.0
}

fn calibrated_speed(ui_speed: f32, model: &str, flagship: bool, normalize_model: bool) -> f32 {
    if !normalize_model {
        return ui_speed.clamp(0.75, 2.00);
    }
    (ui_speed * model_base_speed(model, flagship)).clamp(0.75, 2.00)
}

fn find_time_stretch_helper() -> Option<PathBuf> {
    if let Ok(custom) = env::var("KITTEN_READER_APP_BIN") {
        let p = PathBuf::from(custom);
        if p.is_file() {
            return Some(p);
        }
    }
    if let Ok(exe) = env::current_exe() {
        if let Some(dir) = exe.parent() {
            let sibling = dir.join("KittenReader");
            if sibling.is_file() {
                return Some(sibling);
            }
            // Dev fallback when invoked from target/release/kitten-read.
            if let Some(repo_root) = dir.parent().and_then(|p| p.parent()) {
                let dev_app = repo_root.join("build/KittenReader.app/Contents/MacOS/KittenReader");
                if dev_app.is_file() {
                    return Some(dev_app);
                }
            }
        }
    }
    None
}

fn time_stretch_wav_in_place(wav_path: &Path, speed: f32) -> Result<(), String> {
    if (speed - 1.0).abs() <= 0.02 {
        return Ok(());
    }
    let helper = find_time_stretch_helper()
        .ok_or_else(|| "KittenReader Time-Stretch-Helper nicht gefunden".to_string())?;
    let tmp_out = wav_path.with_extension(format!("stretch_{}.wav", std::process::id()));
    let status = Command::new(&helper)
        .arg("--time-stretch")
        .arg(wav_path)
        .arg(&tmp_out)
        .arg(format!("{speed:.3}"))
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .status()
        .map_err(|e| format!("Time-Stretch start: {e}"))?;
    if !status.success() || !tmp_out.is_file() {
        let _ = fs::remove_file(&tmp_out);
        return Err("Offline Time-Stretch fehlgeschlagen".to_string());
    }
    if let Err(e) = fs::rename(&tmp_out, wav_path) {
        let copy_res = fs::copy(&tmp_out, wav_path);
        let _ = fs::remove_file(&tmp_out);
        copy_res.map_err(|ce| format!("Time-Stretch speichern: {e} / {ce}"))?;
    }
    Ok(())
}

#[allow(clippy::too_many_arguments)]
fn export_cache_hash(
    active_model: &str,
    voice: &str,
    lang: &str,
    speed: f32,
    normalize_model: bool,
    quality: &str,
    sentence_pause_ms: u64,
    ref_audio: &str,
    ref_text: &str,
    start_word: usize,
    start_offset: usize,
    cleaned: &str,
) -> u64 {
    let ref_meta = if !ref_audio.is_empty() {
        fs::metadata(ref_audio)
            .ok()
            .map(|m| {
                let mtime = m
                    .modified()
                    .ok()
                    .and_then(|t| t.duration_since(UNIX_EPOCH).ok())
                    .map(|d| d.as_secs())
                    .unwrap_or(0);
                format!("{}:{mtime}", m.len())
            })
            .unwrap_or_default()
    } else {
        String::new()
    };
    let speed_s = format!("{speed:.2}");
    let norm_s = if normalize_model { "1" } else { "0" };
    let pause_s = sentence_pause_ms.to_string();
    let sw_s = start_word.to_string();
    let so_s = start_offset.to_string();
    let mut h: u64 = 0xcbf29ce484222325;
    for part in [
        active_model,
        voice,
        lang,
        speed_s.as_str(),
        norm_s,
        quality,
        pause_s.as_str(),
        ref_audio,
        ref_meta.as_str(),
        ref_text,
        sw_s.as_str(),
        so_s.as_str(),
        cleaned,
    ] {
        for &b in part.as_bytes() {
            h ^= u64::from(b);
            h = h.wrapping_mul(0x100000001b3);
        }
        h ^= 0xff;
        h = h.wrapping_mul(0x100000001b3);
    }
    h
}

struct Config {
    model: String,
    voice: String,
    lang: String,
    speed: f32,
    quality: String,
    normalize_model: bool,
    sentence_pause_ms: u64,
    ref_audio: String,
    ref_text: String,
    output_path: String,
    wav_bits: u16,
    target_lufs: Option<f64>,
    postprocess_args: Option<(String, String, u16, Option<f64>)>,
    start_word: usize,
    start_offset: usize,
    session_id: u64,
    no_state: bool,
    use_clipboard: bool,
    use_stdin: bool,
    stop_only: bool,
    stop_daemon: bool,
    warmup_only: bool,
    list_voices: bool,
    unload_only: bool,
    engine_status: bool,
    set_idle_ttl: Option<i64>,
    help: bool,
    parse_error: Option<String>,
    text_parts: Vec<String>,
}

fn parse_args(args: &[String]) -> Config {
    let mut cfg = Config {
        model: env::var("KITTEN_MODEL").unwrap_or_else(|_| "KittenML/kitten-tts-2-nano".to_string()),
        voice: env::var("KITTEN_VOICE").unwrap_or_else(|_| "Eleanor".to_string()),
        lang: env::var("KITTEN_LANG").unwrap_or_else(|_| "en".to_string()),
        speed: 1.1,
        quality: "standard".to_string(),
        normalize_model: false,
        sentence_pause_ms: 180,
        ref_audio: String::new(),
        ref_text: String::new(),
        output_path: String::new(),
        wav_bits: 16,
        target_lufs: None,
        postprocess_args: None,
        start_word: 0,
        start_offset: 0,
        session_id: 0,
        no_state: false,
        use_clipboard: false,
        use_stdin: false,
        stop_only: false,
        stop_daemon: false,
        warmup_only: false,
        list_voices: false,
        unload_only: false,
        engine_status: false,
        set_idle_ttl: None,
        help: false,
        parse_error: None,
        text_parts: Vec::new(),
    };

    let mut i = 0;
    let mut after_double_dash = false;
    while i < args.len() {
        if after_double_dash {
            cfg.text_parts.push(args[i].clone());
            i += 1;
            continue;
        }
        match args[i].as_str() {
            "--" => after_double_dash = true,
            "-h" | "--help" => cfg.help = true,
            "--stop" => cfg.stop_only = true,
            "--stop-daemon" => cfg.stop_daemon = true,
            "--warmup" => cfg.warmup_only = true,
            "--list-voices" | "--voices" => cfg.list_voices = true,
            "--unload" => cfg.unload_only = true,
            "--engine-status" => cfg.engine_status = true,
            "--set-idle-ttl" if i + 1 < args.len() => {
                i += 1;
                cfg.set_idle_ttl = Some(args[i].parse::<i64>().unwrap_or(-1));
            }
            "--clipboard" => cfg.use_clipboard = true,
            "--stdin" => cfg.use_stdin = true,
            "--no-state" => cfg.no_state = true,
            "--model" if i + 1 < args.len() => {
                i += 1;
                cfg.model = args[i].clone();
            }
            "--voice" if i + 1 < args.len() => {
                i += 1;
                cfg.voice = args[i].clone();
            }
            "--lang" if i + 1 < args.len() => {
                i += 1;
                cfg.lang = args[i].clone();
            }
            "--speed" if i + 1 < args.len() => {
                i += 1;
                cfg.speed = args[i].parse::<f32>().unwrap_or(1.1).clamp(0.9, 1.6);
            }
            "--quality" if i + 1 < args.len() => {
                i += 1;
                let q = args[i].trim().to_lowercase();
                cfg.quality = if matches!(q.as_str(), "int4" | "int8" | "fast" | "compact" | "standard" | "high") {
                    q
                } else {
                    "standard".to_string()
                };
            }
            "--normalize-model" => cfg.normalize_model = true,
            "--sentence-pause" if i + 1 < args.len() => {
                i += 1;
                cfg.sentence_pause_ms = args[i].parse::<u64>().unwrap_or(180).min(2000);
            }
            "--output" if i + 1 < args.len() => {
                i += 1;
                cfg.output_path = args[i].clone();
            }
            "--bits" if i + 1 < args.len() => {
                i += 1;
                cfg.wav_bits = if args[i].trim() == "24" { 24 } else { 16 };
            }
            "--lufs" if i + 1 < args.len() => {
                i += 1;
                let raw = args[i].trim().to_lowercase();
                if raw.is_empty() || raw == "none" || raw == "off" {
                    cfg.target_lufs = None;
                } else if let Ok(v) = raw.parse::<f64>() {
                    cfg.target_lufs = Some(v.clamp(-36.0, -6.0));
                }
            }
            "--postprocess-wav" if i + 3 < args.len() => {
                let in_w = args[i + 1].clone();
                let out_w = args[i + 2].clone();
                let bits = if args[i + 3].trim() == "24" { 24 } else { 16 };
                let lufs = if i + 4 < args.len() {
                    let raw = args[i + 4].trim().to_lowercase();
                    i += 4;
                    if raw.is_empty() || raw == "none" || raw == "off" {
                        None
                    } else {
                        raw.parse::<f64>().ok().map(|v| v.clamp(-36.0, -6.0))
                    }
                } else {
                    i += 3;
                    None
                };
                cfg.postprocess_args = Some((in_w, out_w, bits, lufs));
            }
            "--ref-audio" if i + 1 < args.len() => {
                i += 1;
                cfg.ref_audio = args[i].clone();
            }
            "--ref-text" if i + 1 < args.len() => {
                i += 1;
                cfg.ref_text = args[i].clone();
            }
            "--start-word" if i + 1 < args.len() => {
                i += 1;
                cfg.start_word = args[i].parse().unwrap_or(0);
            }
            "--start-offset" if i + 1 < args.len() => {
                i += 1;
                cfg.start_offset = args[i].parse().unwrap_or(0);
            }
            "--session" if i + 1 < args.len() => {
                i += 1;
                cfg.session_id = args[i].parse().unwrap_or(0);
            }
            "--model" | "--voice" | "--lang" | "--speed" | "--quality" | "--sentence-pause" | "--output"
            | "--bits" | "--lufs" | "--ref-audio" | "--ref-text" | "--start-word"
            | "--start-offset" | "--session" | "--set-idle-ttl" | "--postprocess-wav" => {
                cfg.parse_error = Some(format!("Fehlender Wert für Option {}", args[i]));
                break;
            }
            other => cfg.text_parts.push(other.to_string()),
        }
        i += 1;
    }
    cfg
}

fn print_help() {
    println!(
        "kitten-read - Schneller lokaler Vorleser mit KittenTTS 2\n\n\
         Nutzung:\n  \
           kitten-read [OPTIONEN] [--] [TEXT...]\n\n\
         Optionen:\n  \
           --model <ID|PFAD>      TTS-Modell (Standard: KittenML/kitten-tts-2-nano)\n  \
           --voice <NAME>         Stimme (z. B. Paul, Anna, Jonas, Eleanor)\n  \
           --lang <CODE>          Sprache (en, de, fr, es, it, ...; Standard: en)\n  \
           --speed <FAKTOR>       Geschwindigkeit 0.9 bis 1.6 (Standard: 1.1)\n  \
           --quality <STUFE>      Modell-Qualität (int4|int8|fast|compact|standard|high)\n  \
           --normalize-model      Lautstärke & 1.0x-Grundtempo über alle Modelle angleichen\n  \
           --sentence-pause <MS>  Feste Satzpause in ms, unabhängig vom Tempo (Standard: 180)\n  \
           --output <WAV-PFAD>    Text als WAV-Audiodatei exportieren statt abspielen\n  \
           --bits <16|24>         WAV-Bittiefe beim Export (Standard: 16)\n  \
           --lufs <WERT|none>     Ziel-Lautheit beim Export, z. B. -16.0 (ITU-R BS.1770-4)\n  \
           --start-word <IDX>     Ab 0-basiertem Wort-Index vorlesen\n  \
           --start-offset <IDX>   Ab Zeichen-Offset im Text vorlesen\n  \
           --ref-audio <PFAD>     Audio-Sample für Voice Cloning (5-30s WAV/M4A/MP3)\n  \
           --ref-text <TEXT>      Optionales Transkript zum Referenz-Audio\n  \
           --list-voices          Verfügbare Stimmen des Modells als JSON ausgeben\n  \
           --clipboard            Text aus der Zwischenablage vorlesen\n  \
           --stdin                Text von Standardeingabe lesen\n  \
           --no-state             Abspielen ohne Live-Status / Lesezeichen zu verändern\n  \
           --stop                 Laufende Sprachausgabe sofort stoppen\n  \
           --stop-daemon          Sprachausgabe und Hintergrund-Daemon beenden\n  \
           --warmup               Hintergrund-Daemon vorab starten\n  \
           -h, --help             Hilfe anzeigen"
    );
}

fn main() {
    let args: Vec<String> = env::args().skip(1).collect();
    let cfg = parse_args(&args);

    if cfg.help {
        print_help();
        return;
    }
    if let Some(err) = cfg.parse_error {
        eprintln!("Fehler: {err}");
        std::process::exit(2);
    }
    if let Some((in_w, out_w, bits, lufs)) = cfg.postprocess_args {
        match postprocess_wav_streaming(Path::new(&in_w), Path::new(&out_w), bits, lufs) {
            Ok(st) => {
                let lufs_json = match st.measured_lufs {
                    Some(v) => format!("{v:.2}"),
                    None => "null".to_string(),
                };
                println!(
                    "{{\"ok\":true,\"sr\":{},\"bits\":{},\"measuredLufs\":{},\"appliedGainDb\":{:.2}}}",
                    st.sample_rate, st.bits, lufs_json, st.applied_gain_db
                );
            }
            Err(e) => {
                eprintln!("Fehler: {e}");
                std::process::exit(1);
            }
        }
        return;
    }
    if cfg.stop_daemon {
        stop_daemon();
        return;
    }
    if cfg.stop_only {
        stop_playback(Some("stopped"), cfg.session_id);
        return;
    }
    if cfg.warmup_only {
        if let Err(e) = ensure_daemon() {
            eprintln!("Fehler: {e}");
            std::process::exit(1);
        }
        println!("KittenTTS-Daemon ist bereit.");
        return;
    }
    if cfg.unload_only {
        unload_model(&cfg.model);
        return;
    }
    if let Some(ttl) = cfg.set_idle_ttl {
        if UnixStream::connect(sock_path()).is_ok() {
            let _ = send_daemon_request(&format!("SET_IDLE_TTL\t{ttl}\n"));
        }
        return;
    }
    if cfg.engine_status {
        if let Err(e) = ensure_daemon() {
            eprintln!("Fehler: {e}");
            std::process::exit(1);
        }
        match engine_command("ENGINE_STATUS") {
            Ok(json) => println!("{json}"),
            Err(e) => {
                eprintln!("Fehler: {e}");
                std::process::exit(1);
            }
        }
        return;
    }
    if cfg.list_voices {
        if let Err(e) = ensure_daemon() {
            eprintln!("Fehler: {e}");
            std::process::exit(1);
        }
        match list_voices(&cfg.model) {
            Ok(json) => println!("{json}"),
            Err(e) => {
                eprintln!("Fehler: {e}");
                std::process::exit(1);
            }
        }
        return;
    }

    let export_mode = !cfg.output_path.is_empty();
    let emit_state = !cfg.no_state && !export_mode;

    let raw_text = if !cfg.text_parts.is_empty() {
        if emit_state {
            stop_playback(None, cfg.session_id);
        }
        cfg.text_parts.join(" ")
    } else if cfg.use_stdin {
        if emit_state {
            stop_playback(None, cfg.session_id);
        }
        let mut buf = String::new();
        let _ = std::io::stdin().read_to_string(&mut buf);
        buf
    } else if cfg.use_clipboard {
        if emit_state && stop_playback(Some("stopped"), cfg.session_id) {
            return;
        }
        read_clipboard()
    } else {
        if emit_state && stop_playback(Some("stopped"), cfg.session_id) {
            return;
        }
        let mut buf = String::new();
        if !std::io::stdin().is_terminal() {
            let _ = std::io::stdin().read_to_string(&mut buf);
        }
        if buf.trim().is_empty() {
            read_clipboard()
        } else {
            buf
        }
    };

    let cleaned = clean_text(&raw_text);
    if cleaned.is_empty() {
        return;
    }

    if let Err(e) = ensure_daemon() {
        eprintln!("Fehler: {e}");
        std::process::exit(1);
    }

    // If ref-audio is supplied, automatically route to Flagship KittenTTS 2 if needed.
    let active_model = if !cfg.ref_audio.is_empty() && !is_flagship_model(&cfg.model) {
        "KittenML/kitten-tts-2".to_string()
    } else {
        cfg.model.clone()
    };

    let display_voice = if !cfg.ref_audio.is_empty() {
        Path::new(&cfg.ref_audio)
            .file_stem()
            .and_then(|s| s.to_str())
            .unwrap_or("Klon")
            .to_string()
    } else {
        cfg.voice.clone()
    };

    let flagship = is_flagship_model(&active_model);
    let eff_speed = calibrated_speed(cfg.speed, &active_model, flagship, cfg.normalize_model);
    // Only split Chunk 0 at early clause boundaries for autoregressive flagship models (Ternary/Cloning);
    // ONNX models (Nano/Mini) synthesize full sentences fast enough without risking mid-sentence prosody breaks.
    let chunks = chunk_sentences(
        &cleaned,
        240,
        cfg.start_word,
        cfg.start_offset,
        !export_mode && flagship,
    );
    if chunks.is_empty() {
        if emit_state {
            let _ = fs::remove_file(reader_pid_path());
            write_live_state("idle", "", "", 1.0, 0, 0, 0, cfg.session_id, "");
        }
        return;
    }

    if export_mode {
        // Deterministic chunk-level checkpoint cache for long exports (>= 8 chunks):
        // if an export is aborted mid-chapter, re-running with identical settings resumes cleanly.
        let use_cache = chunks.len() >= 8;
        let cache_dir = if use_cache {
            let h = export_cache_hash(
                &active_model,
                &cfg.voice,
                &cfg.lang,
                eff_speed,
                cfg.normalize_model,
                &cfg.quality,
                cfg.sentence_pause_ms,
                &cfg.ref_audio,
                &cfg.ref_text,
                cfg.start_word,
                cfg.start_offset,
                &cleaned,
            );
            let dir = state_dir().join("export_cache").join(format!("{h:016x}"));
            let _ = fs::create_dir_all(&dir);
            Some(dir)
        } else {
            None
        };

        let mut parts = Vec::with_capacity(chunks.len());
        for (idx, chunk) in chunks.iter().enumerate() {
            if let Some(ref cdir) = cache_dir {
                let cfile = cdir.join(format!("chunk_{idx:04}.wav"));
                if cfile.is_file() {
                    if let Ok(pcm) = read_pcm_wav(&cfile) {
                        parts.push(pcm);
                        continue;
                    }
                    let _ = fs::remove_file(&cfile);
                }
            }
            match synthesize(
                &active_model,
                &chunk.text,
                &cfg.voice,
                &cfg.lang,
                eff_speed,
                &cfg.ref_audio,
                &cfg.ref_text,
                cfg.normalize_model,
                &cfg.quality,
            ) {
                Ok(synth) => {
                    let read_res = read_pcm_wav(Path::new(&synth.wav_path));
                    if let Some(ref cdir) = cache_dir {
                        let cfile = cdir.join(format!("chunk_{idx:04}.wav"));
                        if fs::rename(&synth.wav_path, &cfile).is_err() {
                            let _ = fs::copy(&synth.wav_path, &cfile);
                            let _ = fs::remove_file(&synth.wav_path);
                        }
                    } else {
                        let _ = fs::remove_file(&synth.wav_path);
                    }
                    match read_res {
                        Ok(pcm) => parts.push(pcm),
                        Err(e) => {
                            eprintln!("Export-Fehler: {e}");
                            std::process::exit(1);
                        }
                    }
                }
                Err(e) => {
                    eprintln!("TTS-Fehler: {e}");
                    std::process::exit(1);
                }
            }
        }
        let out_path = Path::new(&cfg.output_path);
        let pause_flags: Vec<bool> = chunks.iter().map(|c| c.is_sentence_end).collect();
        if let Err(e) = write_stitched_wav(out_path, &parts, &pause_flags, cfg.sentence_pause_ms) {
            eprintln!("Export-Fehler: {e}");
            std::process::exit(1);
        }
        // Apply pitch-preserving offline time-stretch for models without native speed (Ternary,
        // Voice Cloning, and custom KITTEN2 models), re-checking after download/synthesis.
        let is_k2 = flagship || is_flagship_model(&active_model);
        let stretch_speed = calibrated_speed(cfg.speed, &active_model, is_k2, cfg.normalize_model);
        if is_k2 && (stretch_speed - 1.0).abs() > 0.02 {
            if let Err(e) = time_stretch_wav_in_place(out_path, stretch_speed) {
                eprintln!("Export-Fehler: {e}");
                std::process::exit(1);
            }
        }
        // Apply streaming ITU-R BS.1770-4 LUFS normalization + -1 dBTP limiter + 16/24-bit WAV output in Rust.
        if cfg.target_lufs.is_some() || cfg.wav_bits == 24 {
            if let Err(e) = postprocess_wav_streaming(out_path, out_path, cfg.wav_bits, cfg.target_lufs) {
                eprintln!("Export-Fehler: {e}");
                std::process::exit(1);
            }
        }
        if let Some(ref cdir) = cache_dir {
            let _ = fs::remove_dir_all(cdir);
        }
        println!("Exportiert: {}", cfg.output_path);
        return;
    }

    let my_pid = std::process::id();
    if emit_state {
        let _ = fs::write(reader_pid_path(), my_pid.to_string());
    }

    let use_audio_streamer = audio_sock_path().exists() && UnixStream::connect(audio_sock_path()).is_ok();
    let mut stopped_early = false;
    let mut had_error = false;

    if use_audio_streamer {
        // Unified single-pass AVAudioEngine PCM streaming path: every chunk (including Chunk 0)
        // decodes cleanly in one pass with exact word timings at t=0 (zero mid-word splices or
        // sub-chunk buffer underruns), 1-slot background prefetch, 0 ms immediate stop, and
        // gapless cross-chunk queuing on the same AVAudioPlayerNode when no pause is needed.
        let mut pending_pcm: Option<thread::JoinHandle<Result<PcmStreamResult, String>>> = None;
        let mut gapless_conn: Option<GaplessAudioConn> = None;

        for idx in 0..chunks.len() {
            let chunk = &chunks[idx];
            if idx == 0 && emit_state {
                write_live_state(
                    "preparing",
                    &active_model,
                    &display_voice,
                    cfg.speed,
                    chunk.word_start,
                    chunk.word_end,
                    0,
                    cfg.session_id,
                    &chunk.text,
                );
            }

            let pcm_res = match pending_pcm.take() {
                Some(h) => h
                    .join()
                    .unwrap_or_else(|_| Err("Prefetch-Thread abgestürzt".to_string())),
                None => synthesize_pcm_buffered(
                    &active_model,
                    &chunk.text,
                    &cfg.voice,
                    &cfg.lang,
                    eff_speed,
                    &cfg.ref_audio,
                    &cfg.ref_text,
                    cfg.normalize_model,
                    &cfg.quality,
                ),
            };

            if idx + 1 < chunks.len() {
                let next_chunk = chunks[idx + 1].text.clone();
                let m = active_model.clone();
                let v = cfg.voice.clone();
                let l = cfg.lang.clone();
                let s = eff_speed;
                let ra = cfg.ref_audio.clone();
                let rt = cfg.ref_text.clone();
                let nm = cfg.normalize_model;
                let q = cfg.quality.clone();
                pending_pcm = Some(thread::spawn(move || synthesize_pcm_buffered(&m, &next_chunk, &v, &l, s, &ra, &rt, nm, &q)));
            }

            let play_rate = if flagship { eff_speed } else { 1.0 };
            let ends_clause = chunk
                .text
                .split_whitespace()
                .last()
                .is_some_and(is_clause_boundary);
            let pause_after_ms = if idx + 1 < chunks.len() && cfg.sentence_pause_ms > 0 {
                if chunk.is_sentence_end {
                    cfg.sentence_pause_ms
                } else if ends_clause {
                    cfg.sentence_pause_ms.min(110)
                } else {
                    0
                }
            } else {
                0
            };

            match pcm_res {
                Ok(pcm) => {
                    let effective_ms = if flagship {
                        ((pcm.duration_ms as f64) / f64::from(eff_speed.max(0.5))).round() as u64
                    } else {
                        pcm.duration_ms
                    };
                    let scaled_ends = scale_word_ends_ms(&pcm.word_ends_ms, flagship, eff_speed);
                    let on_scheduled = || {
                        if emit_state {
                            write_live_state_ext(
                                "speaking",
                                &active_model,
                                &display_voice,
                                cfg.speed,
                                chunk.word_start,
                                chunk.word_end,
                                effective_ms.max(100),
                                cfg.session_id,
                                &chunk.text,
                                &scaled_ends,
                                false,
                            );
                        }
                    };
                    if pause_after_ms == 0 && !pcm.pcm_bytes.is_empty() {
                        // Gapless cross-chunk queuing: push chunk N+1 onto the active AVAudioPlayerNode
                        // while chunk N is still playing, then wait until chunk N finishes (0.0 ms gap).
                        let need_reopen = match &gapless_conn {
                            Some(c) => c.sample_rate != pcm.sample_rate || (c.rate - play_rate).abs() > 0.01,
                            None => true,
                        };
                        if need_reopen {
                            if let Some(prev) = gapless_conn.take() {
                                if !prev.drain().unwrap_or(false) {
                                    stopped_early = true;
                                    break;
                                }
                            }
                            match GaplessAudioConn::open(pcm.sample_rate, play_rate) {
                                Ok(Some(c)) => gapless_conn = Some(c),
                                Ok(None) => {
                                    stopped_early = true;
                                    break;
                                }
                                Err(e) => {
                                    eprintln!("Fehler bei Audio-Streaming: {e}");
                                    had_error = true;
                                    break;
                                }
                            }
                        }
                        if let Some(conn) = gapless_conn.as_mut() {
                            match conn.push_pcm(&pcm.pcm_bytes) {
                                Ok(true) => {}
                                Ok(false) => {
                                    stopped_early = true;
                                    break;
                                }
                                Err(e) => {
                                    eprintln!("Fehler bei Audio-Streaming: {e}");
                                    had_error = true;
                                    break;
                                }
                            }
                            if conn.queued_buffers > 1 {
                                match conn.wait_prev() {
                                    Ok(true) => {}
                                    Ok(false) => {
                                        stopped_early = true;
                                        break;
                                    }
                                    Err(e) => {
                                        eprintln!("Fehler bei Audio-Streaming: {e}");
                                        break;
                                    }
                                }
                            }
                            on_scheduled();
                        }
                    } else {
                        if let Some(prev) = gapless_conn.take() {
                            if !prev.drain().unwrap_or(false) {
                                stopped_early = true;
                                break;
                            }
                        }
                        match play_pcm_buffered(&pcm, play_rate, on_scheduled) {
                            Ok(true) => {
                                if pause_after_ms > 0 {
                                    if emit_state {
                                        if !sleep_interruptible(pause_after_ms, my_pid) {
                                            stopped_early = true;
                                            break;
                                        }
                                    } else {
                                        thread::sleep(Duration::from_millis(pause_after_ms));
                                    }
                                }
                            }
                            Ok(false) => {
                                stopped_early = true;
                                break;
                            }
                            Err(e) => {
                                eprintln!("Fehler bei Audio-Streaming: {e}");
                                had_error = true;
                                break;
                            }
                        }
                    }
                }
                Err(e) => {
                    eprintln!("TTS-Fehler: {e}");
                    had_error = true;
                    break;
                }
            }
        }
        if !stopped_early {
            if let Some(conn) = gapless_conn.take() {
                if !conn.drain().unwrap_or(false) {
                    stopped_early = true;
                }
            }
        }
        if let Some(h) = pending_pcm.take() {
            let _ = h.join();
        }
    } else {
        // Headless CLI fallback when KittenReader.app is not running: temp WAV + afplay.
        let mut pending: Option<thread::JoinHandle<Result<SynthResult, String>>> = None;

        for idx in 0..chunks.len() {
            let chunk = &chunks[idx];
            if emit_state && pending.is_none() {
                write_live_state(
                    "preparing",
                    &active_model,
                    &display_voice,
                    cfg.speed,
                    chunk.word_start,
                    chunk.word_end,
                    0,
                    cfg.session_id,
                    &chunk.text,
                );
            }

            let wav_res = match pending.take() {
                Some(handle) => handle
                    .join()
                    .unwrap_or_else(|_| Err("Prefetch-Thread abgestürzt".to_string())),
                None => synthesize(
                    &active_model,
                    &chunk.text,
                    &cfg.voice,
                    &cfg.lang,
                    eff_speed,
                    &cfg.ref_audio,
                    &cfg.ref_text,
                    cfg.normalize_model,
                    &cfg.quality,
                ),
            };

            // 1-slot background prefetch so the next sentence is ready before the current one ends
            // (daemon is single-process, so the active model is never loaded twice).
            if idx + 1 < chunks.len() {
                let next_chunk = chunks[idx + 1].text.clone();
                let m = active_model.clone();
                let v = cfg.voice.clone();
                let l = cfg.lang.clone();
                let s = eff_speed;
                let ra = cfg.ref_audio.clone();
                let rt = cfg.ref_text.clone();
                let nm = cfg.normalize_model;
                let q = cfg.quality.clone();
                pending = Some(thread::spawn(move || synthesize(&m, &next_chunk, &v, &l, s, &ra, &rt, nm, &q)));
            }

            let afplay_rate = if flagship { Some(eff_speed) } else { None };
            match wav_res {
                Ok(synth) => {
                    let effective_ms = if flagship {
                        ((synth.duration_ms as f64) / f64::from(eff_speed.max(0.5))).round() as u64
                    } else {
                        synth.duration_ms
                    };
                    let scaled_ends = scale_word_ends_ms(&synth.word_ends_ms, flagship, eff_speed);
                    if emit_state {
                        write_live_state_ext(
                            "speaking",
                            &active_model,
                            &display_voice,
                            cfg.speed,
                            chunk.word_start,
                            chunk.word_end,
                            effective_ms.max(100),
                            cfg.session_id,
                            &chunk.text,
                            &scaled_ends,
                            false,
                        );
                    }
                    match play_wav(&synth.wav_path, afplay_rate, emit_state) {
                        Ok(true) => {
                            // Fixed wall-clock pause between sentences (completely ignores speech speed!).
                            // Never insert a sentence pause after an adaptive Chunk-0 clause split.
                            if idx + 1 < chunks.len() && chunk.is_sentence_end && cfg.sentence_pause_ms > 0 {
                                if emit_state {
                                    if !sleep_interruptible(cfg.sentence_pause_ms, my_pid) {
                                        stopped_early = true;
                                        cleanup_pending(pending.take());
                                        break;
                                    }
                                } else {
                                    thread::sleep(Duration::from_millis(cfg.sentence_pause_ms));
                                }
                            }
                        }
                        Ok(false) => {
                            stopped_early = true;
                            cleanup_pending(pending.take());
                            break;
                        }
                        Err(e) => {
                            let _ = fs::remove_file(Path::new(&synth.wav_path));
                            cleanup_pending(pending.take());
                            eprintln!("Fehler bei Wiedergabe: {e}");
                            had_error = true;
                            break;
                        }
                    }
                }
                Err(e) => {
                    cleanup_pending(pending.take());
                    eprintln!("TTS-Fehler: {e}");
                    had_error = true;
                    break;
                }
            }
        }

        cleanup_pending(pending.take());
    }
    if emit_state {
        remove_pid_if_matches(&reader_pid_path(), my_pid);
        if !stopped_early {
            write_live_state("idle", "", "", 1.0, 0, 0, 0, cfg.session_id, "");
        }
    }
    if had_error {
        std::process::exit(1);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn clean_text_normalizes_whitespace_and_control_chars() {
        assert_eq!(
            clean_text("  Hallo\tWelt!\n\r\x07  Stauden   wachsen.\n"),
            "Hallo Welt! Stauden wachsen."
        );
    }

    #[test]
    fn chunk_sentences_handles_utf8_and_sentence_bounds() {
        let s = "Stauden brauchen einen passenden Standort für kräftiges Wachstum. \
                 Bei zu viel Stickstoff wird das Gewebe weich und anfällig für Mehltau.";
        let chunks = chunk_sentences(s, 240, 0, 0, false);
        assert_eq!(chunks.len(), 2);
        assert!(chunks[0].text.ends_with("Wachstum."));
        assert!(chunks[0].is_sentence_end);
        assert_eq!(chunks[0].word_start, 0);
        assert_eq!(chunks[0].word_end, 8);
        assert_eq!(chunks[0].char_start, 0);
        assert!(chunks[1].text.ends_with("Mehltau."));
        assert!(chunks[1].is_sentence_end);
        assert_eq!(chunks[1].word_start, 8);
        assert_eq!(chunks[1].word_end, 20);
        assert!(chunks[1].char_start > chunks[0].char_end);
    }

    #[test]
    fn chunk_sentences_fast_first_chunk_splits_at_clause_without_sentence_pause() {
        let s = "Wenn moderne Sprachmodelle lokal auf Apple Silicon laufen, profitieren sowohl schwächere als auch stärkere Macs erheblich. Der zweite Satz bleibt vollständig.";
        let chunks = chunk_sentences(s, 240, 0, 0, true);
        assert_eq!(chunks.len(), 3);
        assert!(chunks[0].text.ends_with("laufen,"));
        assert!(!chunks[0].is_sentence_end);
        assert_eq!(chunks[0].word_start, 0);
        assert_eq!(chunks[1].word_start, chunks[0].word_end);
        assert!(chunks[1].text.ends_with("erheblich."));
        assert!(chunks[1].is_sentence_end);
        assert_eq!(chunks[2].word_start, chunks[1].word_end);
        assert!(chunks[2].is_sentence_end);

        // Long unpunctuated sentence (> max_chars) backtracks to the last comma instead of splitting mid-phrase.
        let long_clause = "Dies ist ein sehr langer erster Hauptsatz ohne Punkt aber mit einem klaren Komma nach einigen Wörtern, danach folgt ein weiterer langer Abschnitt ohne Punkt bis zum Ende.";
        let c_long = chunk_sentences(long_clause, 120, 0, 0, false);
        assert_eq!(c_long.len(), 2);
        assert!(c_long[0].text.ends_with("Wörtern,"));
        assert!(!c_long[0].is_sentence_end);
        assert_eq!(c_long[1].word_start, c_long[0].word_end);
        assert!(c_long[1].text.starts_with("danach"));
    }

    #[test]
    fn chunk_sentences_respects_start_word_and_start_offset() {
        let s = "Eins zwei drei vier fünf. Sechs sieben acht neun zehn.";
        let by_word = chunk_sentences(s, 240, 3, 0, false);
        assert_eq!(by_word.len(), 1);
        assert_eq!(by_word[0].word_start, 3);
        assert_eq!(by_word[0].word_end, 10);
        assert!(by_word[0].text.starts_with("vier"));

        let by_char = chunk_sentences(s, 240, 0, 26, false);
        assert_eq!(by_char.len(), 1);
        assert_eq!(by_char[0].word_start, 5);
        assert!(by_char[0].text.starts_with("Sechs"));
    }

    #[test]
    fn parse_synth_response_handles_duration_and_legacy_fallback() {
        let with_ms = parse_synth_response("/tmp/kitten_a.wav\t2480\t420,980,2480").unwrap();
        assert_eq!(with_ms.wav_path, "/tmp/kitten_a.wav");
        assert_eq!(with_ms.duration_ms, 2480);
        assert_eq!(with_ms.word_ends_ms, vec![420, 980, 2480]);

        let legacy = parse_synth_response("/tmp/kitten_b.wav").unwrap();
        assert_eq!(legacy.wav_path, "/tmp/kitten_b.wav");
        assert_eq!(legacy.duration_ms, 1500);
        assert!(legacy.word_ends_ms.is_empty());
    }

    #[test]
    fn scale_word_ends_ms_adjusts_flagship_speed_monotonically() {
        let raw = vec![320, 800, 1600];
        let scaled = scale_word_ends_ms(&raw, true, 1.6);
        assert_eq!(scaled, vec![200, 500, 1000]);
        assert_eq!(scale_word_ends_ms(&raw, false, 1.6), raw);
    }

    #[test]
    fn parse_args_respects_double_dash_and_cloning_flags() {
        let args: Vec<String> = vec![
            "--model",
            "KittenML/kitten-tts-2",
            "--ref-audio",
            "/tmp/voice.wav",
            "--sentence-pause",
            "400",
            "--output",
            "/tmp/out.wav",
            "--no-state",
            "--start-word",
            "7",
            "--start-offset",
            "42",
            "--session",
            "9",
            "--",
            "--stop",
        ]
        .into_iter()
        .map(String::from)
        .collect();
        let cfg = parse_args(&args);
        assert_eq!(cfg.model, "KittenML/kitten-tts-2");
        assert_eq!(cfg.ref_audio, "/tmp/voice.wav");
        assert_eq!(cfg.sentence_pause_ms, 400);
        assert_eq!(cfg.output_path, "/tmp/out.wav");
        assert!(cfg.no_state);
        assert_eq!(cfg.start_word, 7);
        assert_eq!(cfg.start_offset, 42);
        assert_eq!(cfg.session_id, 9);
        assert!(!cfg.stop_only);
        assert_eq!(cfg.text_parts, vec!["--stop"]);
    }

    #[test]
    fn write_stitched_wav_inserts_exact_speed_independent_silence() {
        let p1 = WavPcm {
            sample_rate: 24000,
            channels: 1,
            bits_per_sample: 16,
            data: vec![1u8; 480], // 10 ms
        };
        let p2 = WavPcm {
            sample_rate: 24000,
            channels: 1,
            bits_per_sample: 16,
            data: vec![2u8; 480], // 10 ms
        };
        let tmp = env::temp_dir().join(format!("kitten_stitch_test_{}.wav", std::process::id()));
        write_stitched_wav(&tmp, &[p1, p2], &[true, true], 200).unwrap();
        let stitched = read_pcm_wav(&tmp).unwrap();
        // 480 + 480 + (24000 * 0.200 * 2 bytes = 9600 bytes) = 10560 bytes
        assert_eq!(stitched.sample_rate, 24000);
        assert_eq!(stitched.data.len(), 10560);
        assert!(stitched.data[480..480 + 9600].iter().all(|&b| b == 0));

        // Mid-sentence split (is_sentence_end == false) inserts no full sentence pause.
        let p3 = WavPcm { sample_rate: 24000, channels: 1, bits_per_sample: 16, data: vec![1u8; 480] };
        let p4 = WavPcm { sample_rate: 24000, channels: 1, bits_per_sample: 16, data: vec![2u8; 480] };
        write_stitched_wav(&tmp, &[p3, p4], &[false, true], 200).unwrap();
        let no_pause = read_pcm_wav(&tmp).unwrap();
        let _ = fs::remove_file(&tmp);
        assert_eq!(no_pause.data.len(), 960);
    }

    #[test]
    fn parse_args_flags_missing_option_value_as_error() {
        let m = parse_args(&["--model".to_string()]);
        assert!(m.parse_error.is_some());
        assert!(m.text_parts.is_empty());

        let s = parse_args(&["--speed".to_string()]);
        assert!(s.parse_error.is_some());

        let q = parse_args(&["--quality".to_string()]);
        assert!(q.parse_error.is_some());
        assert_eq!(parse_args(&["--quality".to_string(), "high".to_string()]).quality, "high");
        assert_eq!(parse_args(&["--quality".to_string(), "int4".to_string()]).quality, "int4");
        assert_eq!(parse_args(&["--quality".to_string(), "bogus".to_string()]).quality, "standard");
    }

    #[test]
    fn calibrated_speed_normalizes_model_base_tempos() {
        // Off (default): preserve each model's original speed 1:1.
        assert!(!parse_args(&["Hallo".to_string()]).normalize_model);
        assert!(parse_args(&["--normalize-model".to_string(), "Hallo".to_string()]).normalize_model);
        assert!((calibrated_speed(1.0, "KittenML/kitten-tts-2-mini", false, false) - 1.00).abs() < 1e-4);
        assert!((calibrated_speed(1.0, "KittenML/kitten-tts-2", true, false) - 1.00).abs() < 1e-4);
        // On: calibrate model base speeds to a common 1.0x reference.
        assert!((calibrated_speed(1.0, "KittenML/kitten-tts-2-nano", false, true) - 1.00).abs() < 1e-4);
        assert!((calibrated_speed(1.0, "Supertone/supertonic-3", false, true) - 1.00).abs() < 1e-4);
        assert!((calibrated_speed(1.0, "KittenML/kitten-tts-2-mini", false, true) - 0.90).abs() < 1e-4);
        assert!((calibrated_speed(0.9, "KittenML/kitten-tts-2-mini", false, true) - 0.81).abs() < 1e-4);
        assert!((calibrated_speed(1.0, "KittenML/kitten-tts-2", true, true) - 1.25).abs() < 1e-4);
        assert!((calibrated_speed(1.6, "KittenML/kitten-tts-2", true, true) - 2.00).abs() < 1e-4);
    }

    #[test]
    fn speed_clamps_to_0_9_through_1_6_and_ordinals_do_not_split_sentences() {
        let low = parse_args(&["--speed".to_string(), "0.8".to_string()]);
        let high = parse_args(&["--speed".to_string(), "2.0".to_string()]);
        assert!((low.speed - 0.9).abs() < 1e-6);
        assert!((high.speed - 1.6).abs() < 1e-6);

        let text = "Am 26. November 2026 kostet das Paket ca. 199,50 Euro. Danach sinkt der Preis.";
        let chunks = chunk_sentences(text, 220, 0, 0, false);
        assert_eq!(chunks.len(), 2);
        assert_eq!(chunks[0].text, "Am 26. November 2026 kostet das Paket ca. 199,50 Euro.");
        assert_eq!(chunks[1].text, "Danach sinkt der Preis.");
    }

    #[test]
    fn is_flagship_model_detects_builtin_and_custom_kitten2_configs() {
        assert!(is_flagship_model("KittenML/kitten-tts-2"));
        assert!(!is_flagship_model("KittenML/kitten-tts-2-nano"));
        assert!(!is_flagship_model("KittenML/kitten-tts-2-mini"));

        let base = env::temp_dir().join(format!("kitten_custom_model_test_{}", std::process::id()));
        let custom_k2 = base.join("my_ternary");
        let custom_tiny = base.join("my_tiny");
        fs::create_dir_all(&custom_k2).unwrap();
        fs::create_dir_all(&custom_tiny).unwrap();
        fs::write(custom_k2.join("config.json"), r#"{"type": "KITTEN2", "lm_dir": "lm"}"#).unwrap();
        fs::write(custom_tiny.join("config.json"), r#"{"type": "KITTEN2_TINY", "vocab": "vocab.json"}"#).unwrap();

        assert!(is_flagship_model(custom_k2.to_str().unwrap()));
        assert!(!is_flagship_model(custom_tiny.to_str().unwrap()));

        let _ = fs::remove_dir_all(&base);
    }

    #[test]
    fn export_cache_hash_changes_on_ref_text_and_start_offsets() {
        let base = export_cache_hash("KittenML/kitten-tts-2", "Bruno", "de", 1.1, false, "standard", 200, "/tmp/a.wav", "alt", 0, 0, "Hallo Welt.");
        let diff_norm = export_cache_hash("KittenML/kitten-tts-2", "Bruno", "de", 1.1, true, "standard", 200, "/tmp/a.wav", "alt", 0, 0, "Hallo Welt.");
        let diff_qual = export_cache_hash("KittenML/kitten-tts-2", "Bruno", "de", 1.1, false, "high", 200, "/tmp/a.wav", "alt", 0, 0, "Hallo Welt.");
        let diff_ref_text = export_cache_hash("KittenML/kitten-tts-2", "Bruno", "de", 1.1, false, "standard", 200, "/tmp/a.wav", "neu", 0, 0, "Hallo Welt.");
        let diff_start_word = export_cache_hash("KittenML/kitten-tts-2", "Bruno", "de", 1.1, false, "standard", 200, "/tmp/a.wav", "alt", 5, 0, "Hallo Welt.");
        let diff_start_off = export_cache_hash("KittenML/kitten-tts-2", "Bruno", "de", 1.1, false, "standard", 200, "/tmp/a.wav", "alt", 0, 12, "Hallo Welt.");
        assert_ne!(base, diff_norm);
        assert_ne!(base, diff_qual);
        assert_ne!(base, diff_ref_text);
        assert_ne!(base, diff_start_word);
        assert_ne!(base, diff_start_off);
    }

    #[test]
    fn postprocess_wav_streaming_hits_target_lufs_and_writes_24bit_pcm() {
        for sr in [24_000u32, 44_100u32] {
            let n = (sr as usize) * 3;
            let mut pcm = Vec::with_capacity(n * 2);
            for i in 0..n {
                let t = (i as f64) / f64::from(sr);
                let s = (0.07 * (2.0 * PI * 1000.0 * t).sin() * 32_767.0).round() as i16;
                pcm.extend_from_slice(&s.to_le_bytes());
            }
            let in_path = env::temp_dir().join(format!("kitten_lufs_in_{sr}_{}.wav", std::process::id()));
            let out_path = env::temp_dir().join(format!("kitten_lufs_out_{sr}_{}.wav", std::process::id()));
            write_stitched_wav(
                &in_path,
                &[WavPcm {
                    sample_rate: sr,
                    channels: 1,
                    bits_per_sample: 16,
                    data: pcm,
                }],
                &[true],
                0,
            )
            .unwrap();

            let st1 = postprocess_wav_streaming(&in_path, &out_path, 16, Some(-16.0)).unwrap();
            assert_eq!(st1.sample_rate, sr);
            assert_eq!(st1.bits, 16);
            assert!(st1.measured_lufs.is_some());

            // In-place re-pass to 24-bit should measure tightly at -16.0 LUFS.
            let st2 = postprocess_wav_streaming(&out_path, &out_path, 24, Some(-16.0)).unwrap();
            assert_eq!(st2.bits, 24);
            let m2 = st2.measured_lufs.unwrap();
            assert!((m2 - (-16.0)).abs() < 0.12, "sr={sr} expected -16.0 LUFS, got {m2}");

            // Verify 24-bit WAV header and exact frame count.
            let mut f = File::open(&out_path).unwrap();
            let hdr = read_wav_header(&mut f).unwrap();
            assert_eq!(hdr.bits_per_sample, 24);
            assert_eq!(hdr.total_frames, n as u64);

            let _ = fs::remove_file(&in_path);
            let _ = fs::remove_file(&out_path);
        }
    }
}
