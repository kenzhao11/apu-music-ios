# 音质审计（2026-12-13，只查未改）

方法：5 首歌 × standard/high/lossless 三档，向生产 `POST /api/v1/playbacks`
发与网页/App 相同的请求（ephemeral selected_id），下载实际音频后 ffprobe 量测。
原始数据见 `results.json`，脚本 `audit.py`。

| 歌曲 | 源 | standard | high（网页/App 默认） | lossless | 实际格式/码率/采样率（三种请求一致） |
|---|---|---|---|---|---|
| 《淘汰》陈奕迅 | netease 65528 | MP3 320k 44.1k 11.4MB | 同左 | 同左 | mp3 / 320 kbps / 44100 Hz |
| 首位 QQ 曲目 | tencent | FLAC 921k 44.1k 24.3MB | 同左 | 同左 | flac / ~921 kbps / 44100 Hz |
| 首位曲目 | kugou | MP3 128k 44.1k 4.6MB | 同左 | 同左 | mp3 / 128 kbps / 44100 Hz |
| 首位曲目 | youtubemusic | AAC 128k 44.1k 3.8MB | 同左 | 同左 | aac(mp4) / 128 kbps / 44100 Hz |
| 首位曲目 | applemusic | AAC 252k 48k 7.6MB | 同左 | 同左 | aac(mp4) / 252 kbps / 48000 Hz |

结论：

1. **客户端请求的音质档位不改变实际音频**（三档同一文件）。服务端
   `POST /playbacks` 只回显 quality、实际走固定阶梯 `["high","low"]` 向
   music.op.wiki 解析，从不请求 lossless；直连 op.wiki 以 lossless/high 请求
   QQ 得到的也是同一份 FLAC。故「App 拿不到无损」主要是上游源本身的封顶：
   QQ 本就 FLAC（无损级），网易封顶 MP3 320k，酷狗 128k、YT 128k 是源端上限。
2. 网页与 App 的请求逐字相同（quality=high、ephemeral selected_id、90 秒
   任务缓存），**不存在 App 走不同兜底源或转码压缩**：App 与网页都直连同
   一个 `audio_url`（相对路径拼到 kenmusic 域名后 302 到 CDN），无响度
   标准化、无重编码。App 普通播放解析失败时服务端 `resolveWithFallback`
   可换同名歌曲的其他源（与网页同一服务端逻辑），FM 为单源直连。
3. `AVAudioSession` 类别为 `.playback`、mode `.default`（无 voiceChat）；
   本轮另已改为启动时后台只配置一次（build18）。
4. 听感差异主要来自播放链路无任何修饰（无 EQ/动态）与 iPhone 扬声器频响，
   以及酷狗/YT 源本身的 128k 上限。故本轮按单子做：请求档位偏好
   （无损优先、起播慢降档、界面显示实际音质标）+ AVPlayerItem 挂
   MTAudioProcessingTap 做 EQ/动态/限幅预设（外放与耳机两套参数、
   路由自动切换）。服务端是否honor lossless 档位需另行确认（本仓外）。
