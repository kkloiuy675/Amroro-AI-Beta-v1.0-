# Amroro-AI-Beta-v1.0-

Local Node.js backend + Ollama local AI server and Roblox Studio plugin for **AMRORO AI Studio Pro**.

That If Your Pc Is Very Old Like Me But If You Have Like An RTX 4090 or RTX 5090 Then Download The 70B Parameters Version or The 100B Parameters Version From Ollama or What App You Are Using it

---

## Tested PC Specs (My Old PC)
- **Model:** HP Compaq 8200 Elite CMT PC
- **Processor (CPU):** Intel(R) Core(TM) i7-2600 CPU @ 3.40GHz
- **Installed RAM:** 8.00 GB DDR3 (7.89 GB usable)
- **Graphics Card (GPU):** Intel(R) HD Graphics (32 MB) — CPU-only mode
- **Storage:** 466 GB HDD (WDC WD5000AAKX-22ERMA0)

> **For these specs (or any old 2010–2015 PC with no GPU):**  
> You **must** download **`qwen2.5-coder:3b`** or **`qwen2.5-coder:1.5b`** for smooth coding. Bigger models will be very slow—though it will still work if you don't mind your PC sounding like a jet engine!

---

## Which AI Model Should You Download? (Specs Chart)

| PC Specs (RAM / GPU) | Best Model for Speed | Best Model for Smartest Results | Exact Download Command |
| :--- | :--- | :--- | :--- |
| **Very Old PC (2010–2015)** — 4–8 GB RAM, No GPU | `qwen2.5-coder:0.5b` (~398 MB) | `qwen2.5-coder:1.5b` (~986 MB) | `ollama pull qwen2.5-coder:1.5b` |
| **My PC (i7-2600, 8 GB DDR3, Intel HD)** | `qwen2.5-coder:1.5b` (~986 MB) | `qwen2.5-coder:3b` (~1.9 GB) | `ollama pull qwen2.5-coder:3b` |
| **Mid-Range PC** — 16 GB RAM or 6–8 GB GPU (GTX 1660 / RTX 3060) | `qwen2.5-coder:3b` (~1.9 GB) | `qwen2.5-coder:7b` (~4.7 GB) | `ollama pull qwen2.5-coder:7b` |
| **High-End PC** — 24–32 GB RAM or 12–16 GB GPU (RTX 4070 / 4080) | `qwen2.5-coder:7b` (~4.7 GB) | `qwen2.5-coder:14b` (~9.0 GB) | `ollama pull qwen2.5-coder:14b` |
| **Beast PC** — 24 GB+ VRAM (RTX 3090 / RTX 4090 / RTX 5090) | `qwen2.5-coder:14b` (~9.0 GB) | `qwen2.5-coder:32b` (~20 GB) or 70B/100B models | `ollama pull qwen2.5-coder:32b` |

*(You can use **Ollama** for the easiest command-line setup, or **LM Studio** if you prefer a visual desktop app.)*

---

## Step 1: Install Ollama (Windows)

**Option A — Official One-Line PowerShell Command:**
```powershell
irm [https://ollama.com/install.ps1](https://ollama.com/install.ps1) | iex
