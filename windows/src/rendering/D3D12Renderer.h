#pragma once
#include <windows.h>
#include <memory>
#include <cstddef>
#include "../audio/LoopbackCapture.h"

// The window owns controls and playback state; this object owns D3D12 resources.
class D3D12Renderer {
public:
    D3D12Renderer();
    ~D3D12Renderer();
    D3D12Renderer(const D3D12Renderer&) = delete;
    D3D12Renderer& operator=(const D3D12Renderer&) = delete;
    void init(HWND window, UINT width, UINT height);
    void resize(UINT width, UINT height);
    void draw(float time, float intensity, bool backgroundEnabled, bool audioEnabled, float sensitivity, const AudioFeatures& features, float delta);
    void selectEffect(size_t index);
    HANDLE frameReady() const;
private:
    struct Impl;
    std::unique_ptr<Impl> impl;
};
