use std::env;
use std::io::{Read, Write};
use std::net::TcpStream;
use std::path::{Path, PathBuf};
use std::process::{Child, Command, Stdio};
use std::thread;
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

#[cfg(windows)]
#[link(name = "advapi32")]
extern "system" {
    fn SystemFunction036(random_buffer: *mut u8, random_buffer_length: u32) -> u8;
}

#[derive(Debug, PartialEq, Eq)]
struct CliConfig {
    port: u16,
    repo: Option<PathBuf>,
    data_dir: Option<PathBuf>,
    no_browser: bool,
}

fn parse_args<I>(args: I) -> Result<CliConfig, String>
where
    I: IntoIterator<Item = String>,
{
    let mut cfg = CliConfig {
        port: 18766,
        repo: None,
        data_dir: None,
        no_browser: false,
    };
    let mut iter = args.into_iter();
    while let Some(arg) = iter.next() {
        match arg.as_str() {
            "--port" => {
                let val = iter.next().ok_or("Missing value for --port")?;
                cfg.port = val.parse::<u16>().map_err(|_| format!("Invalid port: {val}"))?;
                if cfg.port == 0 {
                    return Err("Port must be between 1 and 65535".to_string());
                }
            }
            "--repo" => {
                let val = iter.next().ok_or("Missing value for --repo")?;
                cfg.repo = Some(PathBuf::from(val));
            }
            "--data-dir" => {
                let val = iter.next().ok_or("Missing value for --data-dir")?;
                cfg.data_dir = Some(PathBuf::from(val));
            }
            "--no-browser" => {
                cfg.no_browser = true;
            }
            other => {
                return Err(format!("Unknown argument: {other}"));
            }
        }
    }
    Ok(cfg)
}

fn default_data_dir() -> PathBuf {
    if cfg!(windows) {
        let local = env::var_os("LOCALAPPDATA")
            .map(PathBuf::from)
            .unwrap_or_else(|| PathBuf::from("."));
        local.join("Goofy Mendeleev Prod").join("pgdata")
    } else if cfg!(target_os = "macos") {
        let home = env::var_os("HOME").map(PathBuf::from).unwrap_or_else(|| PathBuf::from("."));
        home.join("Library")
            .join("Application Support")
            .join("Goofy Mendeleev Prod")
            .join("pgdata")
    } else {
        let base = env::var_os("XDG_DATA_HOME")
            .map(PathBuf::from)
            .unwrap_or_else(|| {
                env::var_os("HOME")
                    .map(PathBuf::from)
                    .unwrap_or_else(|| PathBuf::from("."))
                    .join(".local")
                    .join("share")
            });
        base.join("goofy-mendeleev-prod").join("pgdata")
    }
}

fn find_repo_root(explicit: Option<&Path>) -> Result<PathBuf, String> {
    if let Some(p) = explicit {
        if p.join("apps/api/dist/index.js").is_file() {
            return Ok(p.to_path_buf());
        }
        return Err(format!("Could not find apps/api/dist/index.js in {}", p.display()));
    }

    let mut candidates: Vec<PathBuf> = Vec::new();
    if let Ok(cwd) = env::current_dir() {
        candidates.push(cwd);
    }
    if let Ok(exe) = env::current_exe() {
        if let Some(dir) = exe.parent() {
            candidates.push(dir.to_path_buf());
        }
    }

    for start in candidates {
        let mut cursor = Some(start.as_path());
        while let Some(dir) = cursor {
            if dir.join("apps/api/dist/index.js").is_file() {
                return Ok(dir.to_path_buf());
            }
            cursor = dir.parent();
        }
    }
    Err("Could not locate goofy-prod repository with built apps/api/dist/index.js. Run `npm run build` first.".to_string())
}

fn generate_session_token() -> String {
    let mut buf = [0u8; 32];

    #[cfg(windows)]
    let filled = {
        // SAFETY: `buf` is valid for writes of 32 bytes; `SystemFunction036` (RtlGenRandom) returns non-zero on success.
        let ok = unsafe { SystemFunction036(buf.as_mut_ptr(), buf.len() as u32) };
        ok != 0
    };

    #[cfg(unix)]
    let filled = if let Ok(mut file) = std::fs::File::open("/dev/urandom") {
        file.read_exact(&mut buf).is_ok()
    } else {
        false
    };

    #[cfg(not(any(windows, unix)))]
    let filled = false;

    if !filled {
        let nanos = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .map(|d| d.as_nanos())
            .unwrap_or(0);
        let pid = std::process::id() as u128;
        let a = nanos ^ pid.wrapping_mul(0x9E37_79B9_7F4A_7C15);
        let b = nanos.rotate_left(41) ^ 0xBF58_476D_1CE4_E5B9;
        buf[..16].copy_from_slice(&a.to_le_bytes());
        buf[16..].copy_from_slice(&b.to_le_bytes());
    }

    buf.iter().map(|b| format!("{b:02x}")).collect()
}

fn is_http_200(response: &str) -> bool {
    response
        .lines()
        .next()
        .map(|line| line.starts_with("HTTP/1.") && line.contains(" 200 "))
        .unwrap_or(false)
}

fn wait_for_ready(port: u16, timeout: Duration, child: &mut Child) -> Result<(), String> {
    let start = Instant::now();
    let addr = format!("127.0.0.1:{port}");
    while start.elapsed() < timeout {
        if let Ok(Some(status)) = child.try_wait() {
            return Err(format!("Local API exited prematurely with status {status}"));
        }
        if let Ok(mut stream) = TcpStream::connect(&addr) {
            let _ = stream.set_read_timeout(Some(Duration::from_secs(2)));
            let req = format!("GET /readyz HTTP/1.1\r\nHost: 127.0.0.1:{port}\r\nConnection: close\r\n\r\n");
            if stream.write_all(req.as_bytes()).is_ok() {
                let mut buf = [0u8; 512];
                if let Ok(n) = stream.read(&mut buf) {
                    let resp = String::from_utf8_lossy(&buf[..n]);
                    if is_http_200(&resp) {
                        return Ok(());
                    }
                }
            }
        }
        thread::sleep(Duration::from_millis(150));
    }
    Err(format!("Timed out waiting for http://{addr}/readyz"))
}

#[cfg(windows)]
fn find_edge() -> Option<PathBuf> {
    for var in ["ProgramFiles(x86)", "ProgramFiles", "LOCALAPPDATA"] {
        if let Some(root) = env::var_os(var) {
            let candidate = PathBuf::from(root).join("Microsoft/Edge/Application/msedge.exe");
            if candidate.is_file() {
                return Some(candidate);
            }
        }
    }
    None
}

fn open_desktop_window(url: &str, data_dir: &Path) -> Option<Child> {
    #[cfg(windows)]
    {
        if let Some(edge) = find_edge() {
            let profile = data_dir
                .parent()
                .unwrap_or(data_dir)
                .join("edge-profile");
            if let Ok(child) = Command::new(edge)
                .arg(format!("--user-data-dir={}", profile.display()))
                .arg("--no-first-run")
                .arg("--no-default-browser-check")
                .arg(format!("--app={url}"))
                .spawn()
            {
                return Some(child);
            }
        }
        let _ = Command::new("cmd").args(["/C", "start", "", url]).spawn();
        None
    }
    #[cfg(target_os = "macos")]
    {
        let _ = Command::new("open").arg(url).spawn();
        let _ = data_dir;
        None
    }
    #[cfg(all(unix, not(target_os = "macos")))]
    {
        let _ = Command::new("xdg-open").arg(url).spawn();
        let _ = data_dir;
        None
    }
}

fn run() -> Result<(), String> {
    let cfg = parse_args(env::args().skip(1))?;
    let repo = find_repo_root(cfg.repo.as_deref())?;
    let data_dir = cfg.data_dir.unwrap_or_else(default_data_dir);
    let token = generate_session_token();

    let mut api = Command::new("node")
        .arg(repo.join("apps/api/dist/index.js"))
        .current_dir(&repo)
        .env("APP_MODE", "local")
        .env("PORT", cfg.port.to_string())
        .env("HOST", "127.0.0.1")
        .env("GOOFY_DATA_DIR", &data_dir)
        .env("GOOFY_DESKTOP_ACCESS", &token)
        .stdin(Stdio::null())
        .spawn()
        .map_err(|e| format!("Failed to launch Node API: {e}"))?;

    let public_url = format!("http://127.0.0.1:{}/", cfg.port);
    let boot_url = format!("http://127.0.0.1:{}/desktop/boot?token={token}", cfg.port);
    let ready = wait_for_ready(cfg.port, Duration::from_secs(25), &mut api);
    if let Err(err) = ready {
        let _ = api.kill();
        let _ = api.wait();
        return Err(err);
    }

    println!("Goofy Mendeleev Prod ready at {public_url}");
    if !cfg.no_browser {
        if let Some(mut browser) = open_desktop_window(&boot_url, &data_dir) {
            let launched_at = Instant::now();
            let _ = browser.wait();
            if launched_at.elapsed() >= Duration::from_secs(3) {
                let _ = api.kill();
                let _ = api.wait();
                return Ok(());
            }
            println!("Browser handed off to an existing window; API stays running until terminated.");
        }
    }

    let _ = api.wait();
    Ok(())
}

fn main() {
    if let Err(err) = run() {
        eprintln!("Goofy Desktop error: {err}");
        std::process::exit(1);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_cli_flags() {
        let parsed = parse_args(vec![
            "--port".to_string(),
            "19000".to_string(),
            "--no-browser".to_string(),
        ])
        .unwrap();
        assert_eq!(parsed.port, 19000);
        assert!(parsed.no_browser);
        assert!(parse_args(vec!["--port".to_string(), "0".to_string()]).is_err());
    }

    #[test]
    fn detects_http_200_readyz() {
        assert!(is_http_200("HTTP/1.1 200 OK\r\nContent-Type: application/json\r\n\r\n{}"));
        assert!(!is_http_200("HTTP/1.1 503 Service Unavailable\r\n\r\n"));
        assert!(!is_http_200(""));
    }

    #[test]
    fn generates_unique_nonempty_session_token() {
        let token_a = generate_session_token();
        let token_b = generate_session_token();
        assert_eq!(token_a.len(), 64);
        assert_eq!(token_b.len(), 64);
        assert_ne!(token_a, token_b);
        assert!(token_a.chars().all(|c| c.is_ascii_hexdigit()));
        assert!(token_b.chars().all(|c| c.is_ascii_hexdigit()));
    }
}
