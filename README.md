# OptiScaler（XeFG 多倍插帧解锁版）

这是 [OptiScaler](https://github.com/optiscaler/OptiScaler) 的一个分支，基于官方 master 的 [`5685a918`](https://github.com/optiscaler/OptiScaler/commit/5685a918)（2026-11-27）。
做了两件事：在 Intel XeFG 上解锁多倍插帧（最高 6×），并修复切换窗口时的一个闪退。
目前只在《蓝色星原》台服（DX11，RTX 4070 Laptop，DLSS + XeFG）上测过，其他游戏理论上也能用，但没有验证。

## 做了哪些修改

相对官方共改了 11 个文件，+400/−6 行。完整 diff 见本分支的提交记录。

1. **XeFG 多倍插帧解锁**（`OptiScaler/proxies/XeFGUnlock.h`，新文件）
   - Intel 的 `libxess_fg.dll` 在非 Intel 显卡上会把插帧限制在 2×。这里在内存里修改已加载的 DLL 中的 5 处判断，把上限放开到 6×（插 5 帧），**磁盘上的文件不会被改动**。
   - 只支持 `libxess_fg.dll` **1.3.1.78**，因为修改的偏移量是针对这个版本写死的。每一处写入后都会读回校验，任何一处失败就全部回滚，这时 XeFG 照常以原来的 2× 工作。
   - 来源：移植自 [modulus-dot/azurpromilia-toolbox](https://github.com/modulus-dot/azurpromilia-toolbox) 附带的 OptiScaler 改版（`azur2`）。
2. **插帧倍数设置失败时不再记成已生效**（`XeFG_Dx12.cpp`）：`SetNumInterpolatedFrames` 返回成功后，才更新当前倍数并触发 FG 切换。
3. **修复切窗口闪退**（`menu_overlay_dx.*` 以及各处 resize 和释放路径）
   - 原因：XeFG 的 Present 线程还在画 OptiScaler 覆盖层（菜单、FPS），游戏线程同时在 resize 交换链、释放覆盖层资源，两边抢同一批资源，导致 `0xC0000374` 堆损坏，或者 `Close: 80070057` 后闪退。Alt-Tab、切换窗口和全屏时容易触发。
   - 修复：加了一个全局"resize 进行中"标志 `MenuOverlayDx::ResizeGuard`。resize 前先关上这个标志，并等正在进行的覆盖层绘制结束，最多等 500 ms；绘制前用 `try_lock` 加锁，拿到锁后再检查一次标志。所有会 resize 或销毁交换链的路径都加了这个保护，包括 Dx11wDx12、FGHooks、wrapped swapchain 和 XeFG 的销毁。
   - 切窗口卡死的另一个原因是旧版会强行释放 XeFG 的 backbuffer，官方已在 `34917612` 删掉这段代码。本分支基于新版，自带这个修复。
4. 新增两个配置项：`[XeFG] UnlockMFG`、`[XeFG] MaxInterpolatedFrames`，说明见下面的"使用"。

## 安装

1. 先按官方方式装好 OptiScaler：下载[官方发布包](https://github.com/optiscaler/OptiScaler/releases)（建议用 nightly），把全部文件解压到游戏主程序所在的目录。然后运行 `setup_windows.bat`，或者手动把 `OptiScaler.dll` 改名为 `dxgi.dll`、`winmm.dll` 或 `version.dll` 中的一个（游戏用哪个名字能加载，就用哪个）。
2. 用本分支编译出的 `OptiScaler.dll` 替换掉上一步的 DLL，**文件名保持不变**。
3. 确认游戏目录下的 `libxess_fg.dll` 版本是 1.3.1.78（右键 → 属性 → 详细信息）。版本不对时 OptiScaler 照常工作，只是解锁不会生效。

### 自己编译
需要 Visual Studio 2022（MSVC v143），以及 NuGet 包 `Microsoft.Direct3D.D3D12` 1.615.1 的头文件。Windows SDK 22621 自带的 D3D12 头文件太旧，缺少需要的声明。

```bat
git clone --recursive https://github.com/kunkun9527/OptiScaler
cd OptiScaler
set CL=/I<Microsoft.Direct3D.D3D12.1.615.1 路径>\build\native\include /utf-8
msbuild OptiScaler\OptiScaler.vcxproj -p:Configuration=Release -p:Platform=x64 -t:Rebuild
```
编译结果在 `OptiScaler\x64\Release\a\OptiScaler.dll`。

### 带反作弊的游戏
有些反作弊会拦截未签名的代理 DLL。比如《蓝色星原》的 ACE 会报 `Unknown error (dxgi.dll)`，然后关掉游戏。这种情况可以用本机的自签名证书给 DLL 签名，再把证书加入"当前用户 → 受信任的根"。**注入第三方 DLL 有封号风险，用不用请自行判断。**

## 使用

1. 进游戏，在游戏设置里打开 **DLSS**（或其他超分）。
2. 按 `Insert` 打开 OptiScaler 菜单：FG 输入选 `Upscaler`（OptiFG），输出选 `XeFG`，再选插帧倍数（2×～6×）。
3. 在 `OptiScaler.log` 里看到下面这一行，就说明解锁成功：
   ```
   XeFG unlock: 5 of 5 patches applied (0 skipped), MFG enabled up to 6X
   ```

`OptiScaler.ini` 里相关的设置：

| 设置 | 说明 |
|---|---|
| `[XeFG] UnlockMFG` | 是否打 XeFG 解锁补丁，默认（auto）为 true |
| `[XeFG] MaxInterpolatedFrames` | 解锁后的插帧上限，范围 1～5，默认（auto）为 5，即 6× |
| `[XeFG] InterpolationCount` | 当前插帧数：1 = 2×，2 = 3×……5 = 6×。也可以在菜单里改 |
| `[XeFG] ForceBorderless` | 建议设为 true，XeFG 不支持独占全屏 |

注意：XeFG 在 N 卡上用的是通用着色器，倍数越高，GPU 开销越大，延迟也越高。插帧前的基础帧率最好在 50 以上。

## 许可证

和官方 OptiScaler 一样，使用 [GPL-3.0](LICENSE)。其他文档（Config.md、Features.md 等）都是官方原样，适用于官方版本。
