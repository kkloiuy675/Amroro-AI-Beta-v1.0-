# Amroro-AI-Beta-v1.0-

**Copyright © 2026 THE SWORDFIRE1999. All Rights Reserved.**  
No license is granted for others to copy, modify, redistribute, or claim this code as their own without explicit permission from the owner.

That If Your Pc Is Very Old Like Me But If You Have Like An RTX 4090 or RTX 5090 Then Download The 70B Parameters Version or The 100B Parameters Version From Ollama or What App You Are Using it

---

## Tested PC Specs (My Old PC)
- **Model:** HP Compaq 8200 Elite CMT PC
- **Processor (CPU):** Intel(R) Core(TM) i7-2600 CPU @ 3.40GHz
- **Installed RAM:** 8.00 GB DDR3 (7.89 GB usable)
- **Graphics Card (GPU):** Intel(R) HD Graphics (32 MB) — CPU-only mode
- **Storage:** 466 GB HDD

> **For these specs (or any old 2010–2015 PC with no GPU):**  
> Download **`qwen2.5-coder:3b`** or **`qwen2.5-coder:1.5b`** for smooth coding. Bigger models will be very slow—though it will still work if you don't mind your PC sounding like a jet engine!

---

## Which AI Model Should You Download? (Specs Chart)

| PC Specs (RAM / GPU) | Best Model for Speed | Best Model for Smartest Results | Exact CMD Command |
| :--- | :--- | :--- | :--- |
| **Very Old PC (2010–2015)** — 4–8 GB RAM, No GPU | `qwen2.5-coder:0.5b` | `qwen2.5-coder:1.5b` | `ollama pull qwen2.5-coder:1.5b` |
| **My PC (i7-2600, 8 GB DDR3, Intel HD)** | `qwen2.5-coder:1.5b` | `qwen2.5-coder:3b` | `ollama pull qwen2.5-coder:3b` |
| **Mid-Range PC** — 16 GB RAM / 6–8 GB GPU | `qwen2.5-coder:3b` | `qwen2.5-coder:7b` | `ollama pull qwen2.5-coder:7b` |
| **High-End PC** — 24–32 GB RAM / 12–16 GB GPU | `qwen2.5-coder:7b` | `qwen2.5-coder:14b` | `ollama pull qwen2.5-coder:14b` |
| **Beast PC** — 24 GB+ VRAM (RTX 3090 / 4090 / 5090) | `qwen2.5-coder:14b` | `qwen2.5-coder:32b` or 70B/100B | `ollama pull qwen2.5-coder:32b` |

---

## Official Downloads (Open in Google Chrome)
- **Node.js (LTS):** [https://nodejs.org/en/download](https://nodejs.org/en/download)
- **Ollama (Windows):** [https://ollama.com/download/windows](https://ollama.com/download/windows)

---

## 100% Complete Step-by-Step Setup (Google Chrome + CMD)

### Step 1: Download & Install Node.js
1. Open **Google Chrome** and go to `[https://nodejs.org/en/download](https://nodejs.org/en/download)`.
2. Download and run the **Windows Installer (.msi)**, clicking **Next** until finished.
3. Press **Win + R**, type `cmd`, press **Enter**, and type:
   ```cmd
   node -v
   ```
   *You should see a version number like `v22.x.x` or `v26.x.x`.*

### Step 2: Download & Install Ollama
1. Open **Google Chrome** and go to `[https://ollama.com/download/windows](https://ollama.com/download/windows)`.
2. Download and run `OllamaSetup.exe`.
3. Open a **new CMD window** (`Win + R` -> `cmd` -> **Enter**) and type:
   ```cmd
   ollama --version
   ```
   *You should see your Ollama version number.*

### Step 3: Download Your Local AI Model
In CMD, type the command that matches your PC:
- For **8 GB RAM / Old PC (Recommended)**:
  ```cmd
  ollama pull qwen2.5-coder:3b
  ```
- For **Very Old PC / Faster Speed**:
  ```cmd
  ollama pull qwen2.5-coder:1.5b
  ```
Verify it downloaded by typing:
```cmd
ollama list
```

### Step 4: Download This Project from GitHub
1. In **Google Chrome**, open this GitHub repository page.
2. Click the green **`<> Code`** button, then click **Download ZIP**.
3. Open your **Downloads** folder, right-click the ZIP file, click **Extract All...**, and extract it to a folder (for example, on your **Desktop**).

### Step 5: Open CMD Inside the Project Folder
1. Open the extracted folder so you can see `indeex.js`, `package.json`, `package-lock.json`, and `the plugin script.lua`.
2. Click once on the **address bar at the very top** of File Explorer (where the folder path is shown).
3. Type:
   ```text
   cmd
   ```
4. Press **Enter**. A black Command Prompt window will open directly inside the project folder.

### Step 6: Download All Node.js Packages (`node_modules`)
In that CMD window (inside the project folder), type:
```cmd
npm install
```
Wait for it to finish. When it is done, a new `node_modules` folder will appear inside the project folder automatically.

### Step 7: Check / Create Your `.env` File
Inside the project folder, make sure there is a file named `.env` (no `.txt` at the end) containing:
```env
PORT=3000
SECRET_PIN=1234
GEMINI_ENABLED=true
OLLAMA_ENABLED=true
OLLAMA_BASE_URL=http://127.0.0.1:11434
OLLAMA_MODEL=qwen2.5-coder:3b
GEMINI_API_KEY=#PUTYOURGEMINIAPIKEYHERE#
GROQ_API_KEY=#PUTYOURGROQAPIKEYHERE#
```

### Step 8: Start the AMRORO AI Server
In the same CMD window (inside the project folder), type:
```cmd
node indeex.js
```
*(If you renamed `indeex.js` to `index.js`, type `node index.js` instead.)*

You should see:
```text
AMRORO AI Pro Server running on http://127.0.0.1:3000
```
**Keep this CMD window open while using Roblox Studio.**

### Step 9: Connect Roblox Studio
1. Open **Roblox Studio**.
2. Go to **Game Settings > Security** and enable **Allow HTTP Requests**.
3. Install **AMRORO AI Studio Pro** from the Roblox Creator Store / Plugins tab, or load `the plugin script.lua` as a Local Plugin.
4. Click the **AMRORO AI** button in the Plugins toolbar.
5. Make sure **Base URL** is `[http://127.0.0.1:3000](http://127.0.0.1:3000)` and **PIN** is `1234`, then click **Refresh AI**.

---

## Quick Troubleshooting Commands
- **Check if Ollama is running:** `ollama ps`
- **Start Ollama manually if it says offline:** `ollama serve`
- **Test if the AMRORO server is alive:** `curl [http://127.0.0.1:3000/health](http://127.0.0.1:3000/health)`
