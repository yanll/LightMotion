#pragma once
#include <array>
#include <atomic>
#include <mutex>
#include <thread>

struct AudioFeatures {
    std::array<float,4> levels{};
    std::array<float,4> rawLevels{};
    std::array<float,32> spectrum{};
    std::array<float,256> detailedSpectrum{};
    float beat=0;
    double timestamp=0;
};

class LoopbackCapture {
public:
    ~LoopbackCapture();
    void start();
    void stop();
    AudioFeatures latest() const;
    bool failed() const { return captureFailed.load(); }
private:
    void run();
    mutable std::mutex lock;
    AudioFeatures features;
    std::thread worker;
    std::atomic<bool> stopping{false};
    std::atomic<bool> captureFailed{false};
};
