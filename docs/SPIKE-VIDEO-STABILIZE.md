# SPIKE：视频防抖（v0.9.22 ⑤-1，2026-12-14）

> **结论：判据不成立，功能顺延。** 校正应用与渲染链路是对的（已知轨迹诊断下降
> **74.9%**），瓶颈在 **Vision 平移配准的可靠性**：合成夹具上估计轨迹会低估、偶发
> 失败（返回 0）并漂移，按估计路径平滑后残余运动没有下降（多次为负）。本版只交
> 本报告，不落 `VideoFXSettings.stabilize`。
>
> 工具：`tools/stabilize-spike.swift`（独立 swiftc 产物，不链入应用）。
> 命令：`stabilize-spike <in.mp4> <out.mp4> [smoothWindow] [marginPercent] [--known]`。

## 方法

1. **夹具**：仍然图 / testsrc2 大图，用 ffmpeg `crop` 的 x/y 表达式做已知轨迹的
   平移抖动，3 秒 30fps、640×360，H.264。
   - 混合抖动：`x=320+60sin(2π·2t)+18sin(2π·13t)`，
     `y=180+40sin(2π·1.5t)+14sin(2π·11t)`（低频 + 高频手持感）。
   - 纯水平：`x=320+50sin(2π·2t)`。
   - 静止：同一画面不动（量配准噪声底）。
2. **运动估计**：相邻帧缩到 320 宽，`VNTranslationalImageRegistrationRequest`
   以目标帧为参照，取 `VNImageTranslationAlignmentObservation.alignmentTransform`
   的 tx/ty（按 640/320 放大回全分辨率）。
3. **平滑与校正**：累计轨迹 → 移动平均（窗口 15 / 31）→ 校正量 = 实际 − 平滑；
   CoreImage 以画面中心放大（5% / 20% / 30% 余量）后平移、裁回原尺寸。
4. **输出与复测**：AVAssetWriter H.264；在输出上再跑同一配准，比较帧间位移 RMS，
   下降百分比 = 1 − 输出/输入。`--known` 用合成轨迹替代估计（诊断校正应用本身）。

## 结果（RMS = 帧间位移均方根，像素）

| 夹具 | 窗口/余量 | 输入 RMS | 输出 RMS | 下降 | 备注 |
|---|---|---|---|---|---|
| 静止 | 15 / 5% | 0.00 | 0.87 | — | 编码噪声底 ≈0.9px |
| 混合抖动（testsrc2） | 15 / 5% | 57.70 | 54.42 | **+5.7%** | 校正符号修正后 |
| 混合抖动（testsrc2） | 31 / 30% | 57.70 | 87.14 | −51% | 轨迹漂移，校正放大抖动 |
| 纯水平（testsrc2） | 15 / 20% | 72.61 | 85.53 | −17.8% | 估计 y 有常量偏置 |
| 纯水平（仍然图） | 15 / 20% | 64.44 | 59.47 | +7.7% | 偶发配准失败（返回 0） |
| 混合抖动（噪点仍然图） | 15 / 20% | 17.52 | 56.22 | −221% | 估计严重低估且漂移 |
| **同上 + `--known`（已知轨迹）** | 15 / 20% | 17.52 | 4.39 | **+74.9%** | **校正应用正确** |

耗时：640×360 约 **1.0 ms/帧**（含读写与编码，M 系列本机）；1080p 未测。

## 判据对照（规划稿 ⑤-1）

- 残余运动下降 ≥60%：**不成立**（按估计轨迹最好 +7.7%，多数为负）。
- 无黑边：未达到判据时未评估（20–30% 余量下大位移仍会触边，最大校正量 54–246px）。
- 导出可播放、时长/音轨不变：输出可播放（H.264，90 帧），音轨未包含（spike 只处理
  视频轨）。
- 1080p <30ms/帧：未测（640×360 为 1ms/帧，只能作下界参考）。

## 根因与下一步

- **配准不可靠是主因**：平移配准在低纹理/重复图案上会返回 0 或低估；高频抖动下
  相邻帧位移接近半周期，配准容易锁到错误极值；累计轨迹因此漂移。已知轨迹诊断
  证明平滑 + CoreImage 校正 + 写回链路本身能把残余运动压到 25% 以下。
- 若要继续（建议下一版重新 spike，不直接排期）：
  1. `VNTrackHomographicImageRegistrationRequest` / 光流，全分辨率或 640 宽；
  2. 置信度过滤（配准失败帧用前一帧速度外推）+ 场景切点重置；
  3. 轨迹平滑改为 Savitzky–Golay / Kalman，而不是简单移动平均；
  4. 余量按最大校正量动态计算（当前 20–30% 仍会露边）；
  5. 1080p 性能与滚动快门素材单独压测。
- 产品侧：在根因未解决前不暴露开关，避免"开了更抖"。

## 复现

```bash
# 夹具（仍然图 + 已知轨迹）
ffmpeg -y -f lavfi -i "testsrc2=size=1280x720:rate=1:duration=1" -frames:v 1 /tmp/still.png
ffmpeg -y -loop 1 -i /tmp/still.png \
  -vf "crop=640:360:x='320+50*sin(2*PI*t*2)':y='180+30*sin(2*PI*t*1.5)',format=yuv420p" \
  -t 3 -r 30 -c:v libx264 /tmp/shaky-still.mp4
swiftc -O tools/stabilize-spike.swift -o /tmp/stabilize-spike
/tmp/stabilize-spike /tmp/shaky-still.mp4 /tmp/out.mp4 15 20
/tmp/stabilize-spike /tmp/shaky-still.mp4 /tmp/out-known.mp4 15 20 --known
```

> 注：spike 工具用 `copyNextSampleBuffer()`（macOS 27 标记 deprecated），只用于
> 离线判据，不进应用 target；应用侧若落地需换 `AVAssetReaderOutput.Provider.next()`。
