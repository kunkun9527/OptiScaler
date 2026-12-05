# OptiScaler（XeFG 多倍插帧解锁版）

**中文** | [English](README.en.md)

这是 [OptiScaler](https://github.com/optiscaler/OptiScaler) 的一个分支，基于官方 master 的 [`5685a918`](https://github.com/optiscaler/OptiScaler/commit/5685a918)（2026-11-27）。
主要做了两件事：在 Intel XeFG 上解锁多倍插帧（最高 6×），并修复切换窗口时的一个闪退；另外修了 DLSSG 输出初始化时的一个崩溃，并支持搭配 [MFG Unlocker](https://github.com/dashdogy/MFG-Unlocker) 使用。
目前只在《蓝色星原》台服（DX11，RTX 4070 Laptop，DLSS + XeFG）上测过，其他游戏理论上也能用，但没有验证。

## 做了哪些修改

相对官方共改了 15 个文件，+487/−19 行。完整 diff 见本分支的提交记录。

1. **XeFG 多倍插帧解锁**（`OptiScaler/proxies/XeFGUnlock.h`，新文件）
   - Intel 的 `libxess_fg.dll` 在非 Intel 显卡上会把插帧限制在 2×。这里在内存里修改已加载的 DLL 中的 5 处判断，把上限放开到 6×（插 5 帧），**磁盘上的文件不会被改动**。
   - 只支持 `libxess_fg.dll` **1.3.1.78**，因为修改的偏移量是针对这个版本写死的。每一处写入后都会读回校验，任何一处失败就全部回滚，这时 XeFG 照常以原来的 2× 工作。
   - 来源：移植自 [modulus-dot/azurpromilia-toolbox](https://github.com/modulus-dot/azurpromilia-toolbox) 附带的 OptiScaler 改版（`azur2`）。
2. **插帧倍数设置失败时不再记成已生效**（`XeFG_Dx12.cpp`）：`SetNumInterpolatedFrames` 返回成功后，才更新当前倍数并触发 FG 切换。
3. **修复切窗口闪退**（`menu_overlay_dx.*` 以及各处 resize 和释放路径）
   - 原因：XeFG 的 Present 线程还在画 OptiScaler 覆盖层（菜单、FPS），游戏线程同时在 resize 交换链、释放覆盖层资源，两边抢同一批资源，导致 `0xC0000374` 堆损坏，或者 `Close: 80070057` 后闪退。Alt-Tab、切换窗口和全屏时容易触发。
   - 修复：加了一个全局"resize 进行中"标志 `MenuOverlayDx::ResizeGuard`。resize 前先关上这个标志，并等正在进行的覆盖层绘制结束，最多等 500 ms；绘制前用 `try_lock` 加锁，拿到锁后再检查一次标志。所有会 resize 或销毁交换链的路径都加了这个保护，包括 Dx11wDx12、FGHooks、wrapped swapchain 和 XeFG 的销毁。
   - 切窗口卡死的另一个原因是旧版会强行释放 XeFG 的 backbuffer，官方已在 `34917612` 删掉这段代码。本分支基于新版，自带这个修复。
4. **修复 DLSSG 初始化时 Streamline 异常**（`proxies/Streamline_Proxy.h`）：`FGOutput=DLSSG` 时，`slSetD3DDevice` 会经 NGX 初始化回调到 `D3D12Hooks::HookDevice`，在同一线程里再次进入 `StreamlineProxy::InitWithD3D12`，嵌套的 `slInit` 让 Streamline 抛异常并写出 dump，随后 OptiScaler 提示 "No DLSSG Support"。现在同一线程的重入调用会直接跳过（标志为 `thread_local`，不影响其他线程）。用 XeFG 时不经过这段代码。
5. **兼容 MFG Unlocker**（`dllmain.cpp`、`XeFG_Dx12.cpp`）：MFG Unlocker 会自己给 `libxess_fg.dll` 打补丁，并把它移植的多帧模型放到 XeFG 里（N 卡上可以走张量核心）。和本分支一起用时有两个冲突：本分支的解锁先改了 DLL，MFG 就认不出来（`host_pair_not_profiled`）；XeFG 交换链带 `JITTERED_MV` 标志创建时，移植模型初始化失败（`XeFG: Invalid internal state`）。现在启动时如果 `LoadAsiPlugins` 已开启，且 plugins 目录里有 ProductName 为 `MFG Unlocker` 的 `.asi`，就自动关掉本分支的解锁，并且不再把 `JITTERED_MV` 传给 XeFG。只改仍为 auto 的设置，也不写回 ini。
6. 新增三个配置项：`[XeFG] UnlockMFG`、`[XeFG] MaxInterpolatedFrames`、`[XeFG] StripJitteredMV`，说明见下面的"使用"。

## 安装（蓝色星原台服）

**风险先看**：这是改客户端。游戏有 ACE 反作弊，目前实测能放行，但不代表官方允许，也不保证以后不封，账号风险自负。

1. 完全退出游戏和启动器。到 [Releases](https://github.com/kunkun9527/OptiScaler/releases) 下载 `OptiScaler-XeFG-MFG-unlock-*.zip`。
2. 把压缩包里的**全部内容**复制到 `AzurPromilia.exe` 所在的文件夹，包括 `dxgi.dll`、`OptiScaler.ini`、`OptiScaler\`、`签名工具\` 和说明文件。压缩包里已经带了 `libxess_fg.dll` 1.3.1.78 等运行库，不用再装官方版。
3. 双击 `签名工具\一键签名.bat`（`OptiScaler\plugins\` 里有插件时会一起签）。Windows 弹出“是否安装此证书”时点“是”，看到 `签名成功：Valid` 就完成了。
4. 启动游戏。

**为什么要自己签名**：ACE 会拦截没签名的 `dxgi.dll`，报 `Unknown error (dxgi.dll)` 后关掉游戏。发布包里的 DLL 不带签名，签名工具会在**你自己的电脑上**生成一张只属于你的证书，只信任给当前用户，签完立刻删除私钥。整个过程不需要导入任何别人的证书。脚本源码在 [`tools/sign/`](tools/sign/)。

卸载：先运行 `签名工具\删除签名证书.bat`，再删除上面复制进去的文件。**不要删游戏根目录自带的 `nvngx_dlss.dll`。**

其他游戏：先按官方方式装好 OptiScaler，再用本分支的 DLL 替换官方 DLL，文件名保持不变。多倍解锁要求 `libxess_fg.dll` 是 1.3.1.78，版本不对时只是不解锁，其他功能照常工作。

### 自己编译（开发者用，普通玩家跳过）
普通玩家**不需要编译**，按上面下载 Release、运行一键签名就行。这一节只给想改源码，或者想自己验证 DLL 是由这份源码编出来的人看。

需要 Visual Studio 2022（MSVC v143）和 NuGet 包 `Microsoft.Direct3D.D3D12` 1.615.1 的头文件。Windows SDK 22621 自带的 D3D12 头文件太旧，缺少需要的声明。

```bat
git clone --recursive https://github.com/kunkun9527/OptiScaler
cd OptiScaler
set CL=/I<Microsoft.Direct3D.D3D12.1.615.1 路径>\build\native\include /utf-8
msbuild OptiScaler\OptiScaler.vcxproj -p:Configuration=Release -p:Platform=x64 -p:SolutionDir=%CD%\ -t:Rebuild
```
编译结果在 `x64\Release\a\OptiScaler.dll`。请用 `-t:Rebuild` 做完整重编，增量编译可能在预编译头上报 `/utf-8` 不一致。

## 使用

1. 进游戏，在游戏设置里打开 **DLSS**（或其他超分）。发布包自带的 `OptiScaler.ini` 已经配好：输入 Upscaler、输出 XeFG、2×。
2. 按 `Insert` 打开 OptiScaler 菜单：FG 输入选 `Upscaler`（OptiFG），输出选 `XeFG`，再选插帧倍数（2×～6×）。
3. 在 `OptiScaler.log` 里看到下面这一行，就说明解锁成功：
   ```
   XeFG unlock: 5 of 5 patches applied (0 skipped), MFG enabled up to 6X
   ```

`OptiScaler.ini` 里相关的设置：

| 设置 | 说明 |
|---|---|
| `[XeFG] UnlockMFG` | 是否打 XeFG 解锁补丁，默认（auto）为 true；检测到 MFG Unlocker 时为 false |
| `[XeFG] StripJitteredMV` | 不把 `JITTERED_MV` 标志传给 XeFG，默认（auto）为 false；检测到 MFG Unlocker 时为 true |
| `[XeFG] MaxInterpolatedFrames` | 解锁后的插帧上限，范围 1～5，默认（auto）为 5，即 6× |
| `[XeFG] InterpolationCount` | 当前插帧数：1 = 2×，2 = 3×……5 = 6×。也可以在菜单里改 |
| `[XeFG] ForceBorderless` | 建议设为 true，XeFG 不支持独占全屏 |

注意：XeFG 在 N 卡上用的是通用着色器，倍数越高，GPU 开销越大，延迟也越高。插帧前的基础帧率最好在 50 以上。N 卡可以搭配下面的 MFG Unlocker，把一部分计算交给张量核心。

### 可选：搭配 MFG Unlocker（N 卡）
MFG Unlocker 会把它移植的多帧模型放进 XeFG，在 N 卡上把其中的 int8 计算交给张量核心。实测（《蓝色星原》，RTX 4070 Laptop，3×）和本分支自带的解锁比，GPU 占用低了大约 5%。张量核心更强的显卡，收益可能更明显（目前只在 4070 Laptop 上测过）。

1. 需要 Release `xefg-mfg-v2` 或更新版本的压缩包（v1 没有这个功能），以及 MFG Unlocker 1.7.3 或更新版本。张量核心路线只有 N 卡能用。
2. 把 MFG Unlocker 的 `MFGUnlocker.dll` 改名为 `MFGUnlocker.asi`，放进 `OptiScaler\plugins\`；`OptiScaler.ini` 里设 `[Plugins] LoadAsiPlugins=true`，`UnlockMFG` 和 `StripJitteredMV` 保持 auto。
3. 蓝色星原：放好 `.asi` 后先退出游戏，再运行一次 `签名工具\一键签名.bat`。它会把 `dxgi.dll` 和 `OptiScaler\plugins\` 里还没有有效签名的 `.asi`、`.dll` 用同一张证书一起签，否则 ACE 会拦截插件。
4. 看日志确认：`OptiScaler.log` 里有 `MFG Unlocker found` 和 `XeFG unlock: disabled by config`；MFG 的设置页 Model 显示 `CUDA port`，Tensor cores 不再是 "no layer has run yet"。

不传 `JITTERED_MV` 后，XeFG 不会从运动矢量里扣掉抖动，插出来的帧理论上可能有亚像素级的抖动，实测没看出来。

## 许可证

和官方 OptiScaler 一样，使用 [GPL-3.0](LICENSE)。其他文档（Config.md、Features.md 等）都是官方原样，适用于官方版本。
