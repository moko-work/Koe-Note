# KoeNote

[日本語](README-jp.md)

KoeNote is an offline voice memo app for iPhone and iPad (iOS 17 or later). Record a meeting or lecture, read the transcript with speaker labels, and have any text read aloud — all on your device.

## Download

Get `KoeNote-unsigned.ipa` from the [latest release](https://github.com/moko-work/Koe-Note/releases/latest). The IPA is unsigned, so sign and install it with your own signing tool.

## Features

- Record voice memos and transcribe them on-device in about 100 languages
- Speaker labels, so you can tell who said what, and rename speakers
- Import audio and video files and transcribe them too
- Tap a sentence to play from there, search within a memo, and edit the text
- Export transcripts as text, Markdown, or SRT subtitles, with timestamps and speaker labels if you want them
- Read aloud: paste or import text and follow along as each sentence is highlighted
- Voice settings: pick one of two voices (Mio or Yamato), adjust speed and pitch, and preview
- Save read-aloud audio as WAV or M4A, and replay past readings from the history
- Back up and restore your memos
- Light, dark, or system appearance, with three theme colors

## How to use

1. Tap the microphone in the center of the tab bar and speak. When you stop, transcription starts automatically.
2. Open a memo to read the transcript. Tap a sentence to play from there, and add bookmarks while listening.
3. On the Read Aloud tab, enter or import text and tap Read Aloud. Choose the voice, speed, and pitch on the Voice tab.
4. In Settings, choose the transcription model and language, and manage downloaded models.

## Models and offline use

Transcription models are downloaded inside the app from Settings. Larger models are more accurate and take more space (about 75 MB to 626 MB depending on the model). Speaker identification uses its own model, also downloaded in the app. The read-aloud voices are included in the app and need no download.

After the models you use are downloaded, recording, transcription, and read-aloud all work fully offline, including in airplane mode. Your recordings and transcripts never leave your device.

## Where your data lives

Memos are stored inside the app. Exported transcripts, read-aloud audio, and backups are saved in the KoeNote folder in the Files app, where you can copy or share them.

Deleting the app deletes your memos and downloaded models. Export or back up anything important before deleting.

## License

Personal use and modification are allowed. Redistribution is not permitted. See [LICENSE](LICENSE) for details.

## Credits

- [WhisperKit](https://github.com/argmaxinc/argmax-oss-swift) and SpeakerKit by Argmax — MIT License
- [pyannote](https://github.com/pyannote/pyannote-audio) speaker models — CC-BY-4.0
- [Whisper](https://github.com/openai/whisper) models by OpenAI — MIT License
- [chibi-tts](https://github.com/simulacra-inc/chibi-tts), [chibi-yomi](https://github.com/simulacra-inc/chibi-yomi), and [chibi-runtime](https://github.com/simulacra-inc/chibi-runtime) by simulacra-inc — Apache License 2.0
