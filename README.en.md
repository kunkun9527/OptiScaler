# OptiScaler (XeFG multi-frame generation unlock)

[中文](README.md) | **English**

This is a fork of [OptiScaler](https://github.com/optiscaler/OptiScaler), based on upstream master [`5685a918`](https://github.com/optiscaler/OptiScaler/commit/5685a918) (2026-11-27).
It mainly adds two things: multi-frame generation on Intel XeFG, up to 6×, and a fix for a crash when switching windows. It also fixes a crash during DLSSG output initialization and works together with [MFG Unlocker](https://github.com/dashdogy/MFG-Unlocker).
So far it has only been tested on *Azur Promilia* (Taiwan client; DX11, RTX 4070 Laptop, DLSS + XeFG). Other games should work too, but they are untested.

## Changes

15 files changed compared with upstream, +487/−19 lines. See this branch's commit history for the full diff.

1. **XeFG multi-frame generation unlock** (`OptiScaler/proxies/XeFGUnlock.h`, new file)
   - On non-Intel GPUs, Intel's `libxess_fg.dll` caps frame generation at 2×. This fork patches 5 checks in the DLL after it has been loaded into memory, raising the cap to 6× (5 generated frames). **The file on disk is never modified.**
   - Only `libxess_fg.dll` **1.3.1.78** is supported, because the patch offsets are hard-coded for that build. Every write is read back to verify it. If any step fails, all patches are rolled back and XeFG keeps working at its stock 2× limit.
   - Credit: ported from the modified OptiScaler build (`azur2`) shipped with [modulus-dot/azurpromilia-toolbox](https://github.com/modulus-dot/azurpromilia-toolbox).
2. **Interpolation count is updated only on success** (`XeFG_Dx12.cpp`): the current count is stored, and the FG toggle triggered, only after `SetNumInterpolatedFrames` succeeds.
3. **Fix for a crash when switching windows** (`menu_overlay_dx.*`, plus the resize and teardown paths)
   - Cause: XeFG's present thread could still be drawing the OptiScaler overlay (menu, FPS counter) while the game thread resized the swapchain and released the overlay's resources. The two threads raced on the same resources, which led to `0xC0000374` heap corruption, or to a crash after `Close: 80070057`. Alt-Tab, focus changes and fullscreen switches are the usual triggers.
   - Fix: a global "resize in progress" gate, `MenuOverlayDx::ResizeGuard`. Before a resize, the gate is closed and any overlay draw already in progress is allowed to finish (waiting at most 500 ms). The overlay takes its lock with `try_lock` and checks the gate again once it holds the lock. The guard covers every path that resizes or destroys a swapchain: Dx11wDx12, FGHooks, the wrapped swapchain, and XeFG teardown.
   - Window switching also used to hang because older builds forcibly released XeFG's backbuffers. Upstream removed that code in `34917612`, and this fork is based on a newer upstream, so it includes that fix.
4. **Fix for a Streamline exception during DLSSG initialization** (`proxies/Streamline_Proxy.h`): with `FGOutput=DLSSG`, `slSetD3DDevice` initializes NGX, which calls back into `D3D12Hooks::HookDevice` and re-enters `StreamlineProxy::InitWithD3D12` on the same thread. The nested `slInit` made Streamline throw and write a dump, after which OptiScaler reported "No DLSSG Support". Same-thread re-entrant calls are now skipped (the flag is `thread_local`, so other threads are unaffected). XeFG does not go through this code.
5. **MFG Unlocker compatibility** (`dllmain.cpp`, `XeFG_Dx12.cpp`): MFG Unlocker patches `libxess_fg.dll` itself and loads its ported multi-frame model into XeFG (on NVIDIA GPUs it can run on the tensor cores). Used with this fork there were two conflicts: our unlock had already patched the DLL, so MFG no longer recognized it (`host_pair_not_profiled`); and with the `JITTERED_MV` flag on the XeFG swapchain, the ported model failed to initialize (`XeFG: Invalid internal state`). Now, at startup, if `LoadAsiPlugins` is on and the plugins folder has an `.asi` whose ProductName is `MFG Unlocker`, this fork's unlock is turned off and `JITTERED_MV` is no longer passed to XeFG. Only settings left on auto are changed, and nothing is written back to the ini.
6. Three new settings: `[XeFG] UnlockMFG`, `[XeFG] MaxInterpolatedFrames` and `[XeFG] StripJitteredMV`, described under "Usage" below.

## Installation (Azur Promilia, Taiwan client)

**Risk:** this modifies the game client. The game uses the ACE anti-cheat, which currently lets this through. That does not mean it is allowed, and there is no guarantee it won't lead to bans later. Use it at your own risk.

1. Fully exit the game and its launcher. Download `OptiScaler-XeFG-MFG-unlock-*.zip` from [Releases](https://github.com/kunkun9527/OptiScaler/releases).
2. Copy **everything** in the archive into the folder that contains `AzurPromilia.exe`: `dxgi.dll`, `OptiScaler.ini`, `OptiScaler\`, `签名工具\` (signing tool) and the readme text file. The archive already includes the runtime libraries, such as `libxess_fg.dll` 1.3.1.78, so you don't need to install upstream OptiScaler.
3. Double-click `签名工具\一键签名.bat` (one-click signing; it also signs plugins in `OptiScaler\plugins\`). When Windows asks whether to install the certificate, click **Yes**. You are done when you see `签名成功：Valid` (signed successfully).
4. Start the game.

**Why you sign it yourself:** ACE blocks an unsigned `dxgi.dll`: it shows `Unknown error (dxgi.dll)` and then closes the game. The DLL in the release is unsigned. The signing tool creates a certificate **on your own PC** that belongs only to you and is trusted only for the current user. The private key is deleted as soon as signing finishes, and you never import anyone else's certificate. The script source is in [`tools/sign/`](tools/sign/).

To uninstall: first run `签名工具\删除签名证书.bat` (remove signing certificate), then delete the files you copied in. **Do not delete the game's own `nvngx_dlss.dll` in the game's root folder.**

Other games: install upstream OptiScaler the usual way, then replace its DLL with the one from this fork, keeping the same file name. The multi-frame unlock requires `libxess_fg.dll` 1.3.1.78. With any other version the unlock is simply skipped, and everything else still works.

### Building from source (developers only, players can skip this)
Players **do not need to build anything**. Just download the release and run the signing tool. This section is for people who want to modify the code, or check that the DLL really comes from this source.

You need Visual Studio 2022 (MSVC v143) and the headers from the NuGet package `Microsoft.Direct3D.D3D12` 1.615.1. The D3D12 headers in Windows SDK 22621 are too old and lack required declarations.

```bat
git clone --recursive https://github.com/kunkun9527/OptiScaler
cd OptiScaler
set CL=/I<path to Microsoft.Direct3D.D3D12.1.615.1>\build\native\include /utf-8
msbuild OptiScaler\OptiScaler.vcxproj -p:Configuration=Release -p:Platform=x64 -p:SolutionDir=%CD%\ -t:Rebuild
```
The output is `x64\Release\a\OptiScaler.dll`. Use `-t:Rebuild` for a full rebuild; incremental builds can fail with a `/utf-8` mismatch in the precompiled header.

## Usage

1. In the game's settings, enable **DLSS** (or another upscaler). The `OptiScaler.ini` in the release is preconfigured: input Upscaler, output XeFG, 2×.
2. Press `Insert` to open the OptiScaler menu. Set FG input to `Upscaler` (OptiFG) and output to `XeFG`, then pick the multiplier (2× to 6×).
3. The unlock worked if `OptiScaler.log` contains this line:
   ```
   XeFG unlock: 5 of 5 patches applied (0 skipped), MFG enabled up to 6X
   ```

Related settings in `OptiScaler.ini`:

| Setting | Description |
|---|---|
| `[XeFG] UnlockMFG` | Apply the XeFG unlock patches. Default (auto): true; false when MFG Unlocker is detected |
| `[XeFG] StripJitteredMV` | Don't pass the `JITTERED_MV` flag to XeFG. Default (auto): false; true when MFG Unlocker is detected |
| `[XeFG] MaxInterpolatedFrames` | Maximum generated frames once unlocked, 1 to 5. Default (auto): 5, i.e. 6× |
| `[XeFG] InterpolationCount` | Current generated frames: 1 = 2×, 2 = 3×, … 5 = 6×. Can also be changed in the menu |
| `[XeFG] ForceBorderless` | Recommended: true. XeFG does not support exclusive fullscreen |

Note: on NVIDIA GPUs, XeFG runs on generic shaders, so higher multipliers cost more GPU time and add more latency. A base frame rate of at least 50 FPS before frame generation is recommended. On NVIDIA GPUs, you can add MFG Unlocker (below) to move part of the work to the tensor cores.

### Optional: with MFG Unlocker (NVIDIA)
MFG Unlocker loads its ported multi-frame model into XeFG and, on NVIDIA GPUs, runs the model's int8 work on the tensor cores. In testing (*Azur Promilia*, RTX 4070 Laptop, 3×), GPU usage was about 5% lower than with this fork's own unlock. GPUs with stronger tensor cores may gain more (so far only tested on the 4070 Laptop).

1. You need the `xefg-mfg-v2` release archive or newer (v1 does not have this) and MFG Unlocker 1.7.3 or newer. The tensor-core path only works on NVIDIA GPUs.
2. Rename MFG Unlocker's `MFGUnlocker.dll` to `MFGUnlocker.asi` and put it in `OptiScaler\plugins\`. In `OptiScaler.ini`, set `[Plugins] LoadAsiPlugins=true` and leave `UnlockMFG` and `StripJitteredMV` on auto.
3. Azur Promilia: after placing the `.asi`, exit the game and run `签名工具\一键签名.bat` again. It signs `dxgi.dll` together with any `.asi` or `.dll` in `OptiScaler\plugins\` that has no valid signature, using the same certificate; otherwise ACE blocks the plugin.
4. To check: `OptiScaler.log` contains `MFG Unlocker found` and `XeFG unlock: disabled by config`; on MFG's settings page, Model shows `CUDA port` and Tensor cores no longer says "no layer has run yet".

Without `JITTERED_MV`, XeFG no longer removes jitter from the motion vectors, so generated frames could in theory show sub-pixel jitter. None was visible in testing.

## License

GPL-3.0, the same as upstream OptiScaler ([LICENSE](LICENSE)). The other documents (Config.md, Features.md, etc.) are unchanged from upstream and describe upstream OptiScaler.
