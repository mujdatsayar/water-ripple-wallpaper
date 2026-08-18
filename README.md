# 💧 Water Ripple

An interactive live wallpaper for Windows 10/11. Click anywhere on your desktop
and concentric ripples spread out from that point, refracting your wallpaper as
if it were sitting under water.

Written in raw **WebGL2** — two GPU passes, a single HTML file, zero libraries,
zero dependencies. Once the ripples fade out, rendering stops completely (0% GPU).

<p align="left">
  <a href="https://mujdatsayar.github.io/water-ripple-wallpaper/prototype.html"><img alt="Live demo" src="https://img.shields.io/badge/live%20demo-try%20in%20browser-0aa3d1?style=for-the-badge"></a>
  <img alt="WebGL2" src="https://img.shields.io/badge/WebGL2-no%20dependencies-5b8def?style=for-the-badge">
  <img alt="License" src="https://img.shields.io/badge/license-MIT-green?style=for-the-badge">
</p>

### ▶️ [Try it in your browser](https://mujdatsayar.github.io/water-ripple-wallpaper/prototype.html)

Click the screen, drag and drop your own wallpaper onto the page, and tweak every
parameter live from the panel on the right. `H` hides the panel.

---

## 1. Quick try (no install)

Double-click `prototype.html` — it opens in Chrome or Edge.

- **Click** anywhere → a ripple opens from that point
- Load **your own wallpaper** with "Load wallpaper" in the panel, or just drag the
  file onto the window
- Adjust every parameter live from the panel on the right
- **H** hides and shows the panel
- "Copy settings" puts your favourite configuration on the clipboard as JSON

Play here until you like the result, then move on to step 2.

---

## 2. Installing it on the real desktop — Lively Wallpaper

This is the shortest path that works without writing a standalone app. Lively is
free and open source, and it has already solved attaching to the Windows wallpaper
window (`WorkerW`), multi-monitor support, and pausing when a game launches.

### Steps

1. Install **Lively Wallpaper** (free on the Microsoft Store).
2. Embed the wallpaper — open PowerShell in this folder and run:

   ```powershell
   .\set-wallpaper.ps1
   ```

   With no arguments it finds your **current Windows wallpaper** automatically and
   embeds it into `bg.js`. For a different image:

   ```powershell
   .\set-wallpaper.ps1 -Path "C:\Users\...\photo.jpg"
   ```

   > Why embed at all: Lively opens the page over `file://`, and WebGL cannot load
   > an image from `file://` into a texture (CORS). A base64 data URL counts as
   > same-origin, which sidesteps the restriction cleanly.

3. Lively → **+ (Add Wallpaper)** → **Browse** → pick `index.html` from this folder.
4. Right-click the wallpaper in the library → **Customise**. Thanks to
   `LivelyProperties.json` every setting shows up there as a slider.
5. Mouse input has to be enabled:
   **Lively → Settings → Wallpaper → Interaction → Wallpaper Input → Mouse**

### Notes

- To keep the settings panel off your desktop: when Lively pushes its properties,
  the page automatically switches to "desktop mode" and hides the panel entirely.
- Whenever you change your wallpaper, run `set-wallpaper.ps1` again and reload the
  wallpaper in Lively.
- To remove the embedded image: `.\set-wallpaper.ps1 -Clear`

---

## 3. If you'd rather write your own app

If you don't want to depend on Lively, the same `index.html` runs inside a WebView2
just as well. The pieces you need:

### 3.1 Putting the window behind the icons

On Windows the desktop icons live in the `Progman → SHELLDLL_DefView →
SysListView32` hierarchy. The wallpaper layer is a hidden window called `WorkerW`.

```
1. Find the Progman window:      FindWindow("Progman", null)
2. Send it message 0x052C:       SendMessageTimeout(progman, 0x052C, 0, 0, ...)
   -> Explorer creates a new WorkerW window BEHIND the icons
3. Use EnumWindows to find the WorkerW that has NO SHELLDLL_DefView child
4. Reparent your own window:     SetParent(myHwnd, workerW)
5. Fit the window exactly to the monitor rect (WS_POPUP, unlayered, borderless)
```

When Explorer crashes and restarts this link breaks — listen for the
`TaskbarCreated` message (`RegisterWindowMessage("TaskbarCreated")`) and repeat
steps 1-5.

### 3.2 Capturing clicks

Because the window sits behind the icons it never receives clicks; the desktop
list view swallows them. The fix is a global hook:

```
SetWindowsHookEx(WH_MOUSE_LL, ...)       // or RegisterRawInputDevices
-> on WM_LBUTTONDOWN:
   get the class name of the window under the cursor with WindowFromPoint(pt)
   if it is "SysListView32" / "SHELLDLL_DefView" / "WorkerW" / "Progman"
   -> forward the coordinate to the renderer as a ripple source
   otherwise (a normal application window) -> ignore it
```

To pass the coordinate into the page from WebView2:
`webView.CoreWebView2.ExecuteScriptAsync($"drop({u},{v},1)")`

### 3.3 The settings app

- A separate window plus a tray icon, in **WinUI 3** or **WPF**
- Keep settings in a `settings.json`; on change call
  `livelyPropertyListener(name, val)` in the page via `ExecuteScriptAsync`
  (you can reuse the exact same API)
- Run at startup: `HKCU\Software\Microsoft\Windows\CurrentVersion\Run`

### 3.4 Performance / battery

- Stop rendering while a fullscreen app is in the foreground
  (`SHQueryUserNotificationState` → `QUNS_BUSY` / `QUNS_RUNNING_D3D_FULL_SCREEN`)
- The page already puts itself to sleep once the waves die out (0% GPU)
- Drop the FPS cap to 30 on laptops

### 3.5 Going fully native instead of web

You can port the two shaders to **HLSL** and draw them with DirectX 11, or go with
**Rust + wgpu** / **C# + Silk.NET**. The win: no WebView2 memory overhead and
slightly lower GPU usage. The cost: a few weeks of work and platform lock-in.
The effect is light enough that the WebView2 route is more than good enough in
practice.

---

## 4. How the effect works

Two GPU passes in raw WebGL2, no libraries involved:

**1. Simulation pass** — solves the 2D wave equation on a ping-pong FBO:

```
h(t+1) = 2·h(t) − h(t−1) + c²·∇²h(t)
```

The height field lives in an `RG32F` texture (`.r` = current frame, `.g` =
previous frame). The Laplacian uses a 9-point isotropic stencil — with a 5-point
stencil the rings come out looking square. An absorbing band around the edges
keeps waves from bouncing back off the screen border.

**The critical part:** the linear wave equation is *non-dispersive* — a single
depression spreads forever as **one** ring, and the ring train from the reference
video never forms. So a drop is injected not as a plain dip but as an oscillating
**wave packet**:

```glsl
g = cos(u * π * uRings) * exp(-1.15 * u * u)    // u = distance / radius
```

The "ring count" setting is exactly `uRings` here. On top of that, a drop is
applied across 8 sub-steps with a half-sine envelope rather than in a single
frame — without that instant jump, no black crater forms at the centre.

**2. Render pass** — the surface normal is derived from the gradient of the
height field:

```glsl
grad = tanh(∇h · uHeight)          // tanh: clamps the slope, prevents artefacts
n    = normalize(vec3(-grad, 1))
```

Then three things happen at once:

| | What it does |
|---|---|
| **Refraction** | The wallpaper is sampled offset along `n.xy` → underwater distortion |
| **Chromatic aberration** | R/G/B channels are offset slightly differently → prism/glass feel |
| **Emboss** | `dot(n, L) − L.z` measures the difference from a flat surface → still areas change **not at all** |
| **Specular** | Blinn-Phong highlight, only where there is slope |

A low-frequency FBM noise also bends the sampling coordinate slightly ("organic
warp") — the rings stop being perfect circles and start looking natural.

### Resolution independence

The simulation grid is **not** tied to screen resolution (768 px on the long edge
by default). The timestep is fixed and scaled with the grid size, and damping is
defined in seconds. The result: wavelength, speed and decay time look exactly the
same at 1080p and at 4K, at 60 Hz and at 144 Hz.

---

## 5. Settings glossary

| Setting | What it does |
|---|---|
| Wave strength | Height of the wave produced by a click |
| Drop size | Diameter of the drop — larger means wider, softer rings |
| Ring count | How many concentric rings a single click creates (4 for the reference look) |
| Spread speed | How fast the wave travels outwards (simulation steps per second) |
| Decay time | How many seconds the wave takes to disappear completely |
| Organic warp | Bends the rings slightly for a natural feel |
| Refraction | How many pixels the wallpaper is distorted — the actual "underwater" effect |
| Emboss / shading | Light and shadow contrast along the wave crests |
| Specular | Wet-looking highlights on the peaks |
| Chromatic aberration | Prism effect; higher values give a glassier feel |
| Surface hardness | Overall sharpness of the waves (the main intensity control) |
| Light angle | Direction the shadows fall from |
| Effect opacity | How strongly the effect blends into the wallpaper |
| Detail | Simulation grid — higher means finer rings and more GPU load |
| FPS cap | Upper frame-rate limit |
| Idle sleep | Seconds after the waves stop before rendering halts completely |

### Presets

- **Reference** — soft, low contrast, many rings, long decay
- **Soft** — balanced, for everyday use
- **Wet** — strong refraction, high specular, pronounced glass/water feel
- **Calm** — very subtle, non-distracting

---

## 6. Files

```
index.html            the wallpaper itself (single file, no libraries)
prototype.html        standalone browser build (this is the live demo)
bg.js                 the embedded wallpaper (generated by the PowerShell script)
LivelyProperties.json lets Lively build the settings menu automatically
set-wallpaper.ps1     tool that embeds a wallpaper into bg.js
README.md             this file
LICENSE               MIT
```

## 7. Requirements

- Windows 10/11 and any WebGL2-capable GPU (anything made after 2014)
- For the Lively route: Lively Wallpaper 2.0+
- The `EXT_color_buffer_float` extension is required (standard in Chromium/Edge)

---

## 8. Contributing and license

Found a problem or have an idea?
[Open an issue](https://github.com/mujdatsayar/water-ripple-wallpaper/issues).
Pull requests are welcome.

MIT — see [LICENSE](LICENSE).
