#pragma once

#include "SysUtils.h"
#include <d3d11_4.h>
#include <d3d12.h>
#include <dxgi1_6.h>

namespace MenuOverlayDx
{
ID3D12GraphicsCommandList* MenuCommandList();
void CleanupRenderTarget(bool clearQueue, HWND hWnd);

// Held for the duration of a swapchain resize: overlay rendering on other threads
// (e.g. XeFG's present thread) is skipped while it is alive.
struct ResizeGuard
{
    ResizeGuard();
    ~ResizeGuard();
    ResizeGuard(const ResizeGuard&) = delete;
    ResizeGuard& operator=(const ResizeGuard&) = delete;
};
void Present(IDXGISwapChain* pSwapChain, UINT SyncInterval, UINT Flags,
             const DXGI_PRESENT_PARAMETERS* pPresentParameters, IUnknown* pDevice, HWND hWnd, bool isUWP);
void ApplyThemeStyle();
} // namespace MenuOverlayDx
