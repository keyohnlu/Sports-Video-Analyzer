# sample

A new Flutter project.

## Getting Started

This project is a starting point for a Flutter application.

A few resources to get you started if this is your first Flutter project:

- [Lab: Write your first Flutter app](https://docs.flutter.dev/get-started/codelab)
- [Cookbook: Useful Flutter samples](https://docs.flutter.dev/cookbook)

For help getting started with Flutter development, view the
[online documentation](https://docs.flutter.dev/), which offers tutorials,
samples, guidance on mobile development, and a full API reference.

## Video Analysis Setup

The water polo **video analysis** pipeline lives under `backend/`: it extracts frames with **FFmpeg**, analyzes batches with **OpenAI**, synthesizes the final report with **OpenAI**, and is exposed as **Flask** at `POST /api/analyze-video`. The Flutter app uploads a file to that endpoint (configure `ANALYSIS_API_BASE_URL` in `.env` if the server is not on `http://127.0.0.1:5000`).

### FFmpeg (required)

Frame extraction calls the **FFmpeg** binary on your machine (via `ffmpeg-python`). Install it and ensure `ffmpeg` is on your `PATH`.

**macOS** (Homebrew):

```bash
brew install ffmpeg
```

**Windows**

- **winget:** `winget install Gyan.FFmpeg` (or another FFmpeg package from `winget search ffmpeg`).
- **Chocolatey:** `choco install ffmpeg`.
- **Manual:** download a build from [https://www.gyan.dev/ffmpeg/builds/](https://www.gyan.dev/ffmpeg/builds/) (or the official [https://ffmpeg.org/download.html](https://ffmpeg.org/download.html)), unpack, and add the `bin` folder to your system **PATH**.

Verify: run `ffmpeg -version` in a terminal.

### Python (required for the Flask API)

Install **Python 3.10+** and confirm `python --version` works in the same terminal you use to start the backend.

**Windows:** If you see *“Python was not found… install from the Microsoft Store”*, Windows is using a **stub** instead of a real interpreter. Fix it by either:

- Installing Python: `winget install Python.Python.3.12`, then **close and reopen** the terminal, or  
- **Settings → Apps → Advanced app settings → App execution aliases** — turn **off** the aliases for **python.exe** and **python3.exe** that point at the Microsoft Store.

Run `where python`: the first entry should be under `...\Programs\Python\...` (or `Program Files`), not only `WindowsApps`.

**macOS:** Use [python.org/downloads](https://www.python.org/downloads/) or `brew install python@3.12`.

### API keys (`.env`)

In the project root, create or edit **`.env`** (it is gitignored) and set:

- **`OPENAI_API_KEY`** — used for GPT-4o vision on frame batches **and** for synthesizing the final game report.

Use a real key from [OpenAI](https://platform.openai.com/). Restart the Flask app after changing `.env`.

**Progress logs:** while a video is analyzed, the backend writes step-by-step messages to the console and to `backend/logs/analysis.log` (upload saved → frames extracted → each vision batch → final report).

Python dependencies are listed in `backend/requirements.txt` (includes `ffmpeg-python`, `openai`, `Pillow`, `python-dotenv`, and `Flask`).

**Windows (recommended):** from the repo root, use the helper script so a **local `.venv`** always matches the Python that runs the app (fixes `ModuleNotFoundError: No module named 'flask'` when you have several Pythons installed):

```powershell
cd backend
.\run_server.ps1
```

**Manual install** (any OS): use the **same** `python` you will use to start the app:

```bash
cd backend
python -m pip install -r requirements.txt
python app.py
```

If `pip` installed packages for a different Python than `python`, run `python -m pip install -r requirements.txt` (not plain `pip install`).

### Upload size and formats

- **Recommended:** Keep uploads **under about 500 MB** for practical processing time and memory; very long HD files can take many minutes and many API calls. For production, configure reverse-proxy and Flask body limits (e.g. `MAX_CONTENT_LENGTH`) to match your infrastructure.
- **Formats:** The pipeline is tested with common containers/codecs such as **MP4**, **MOV**, and **AVI**. Other formats may work if FFmpeg can decode them; if extraction fails, try re-encoding to H.264/AAC in MP4.
