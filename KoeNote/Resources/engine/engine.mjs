// chibi-runtimeをWKWebView内で実行し、Swift側とやり取りする
import { load as loadTts } from "./js/tts.mjs";
import { load as loadYomi } from "./js/yomi.mjs";

const VOICES = ["yamato", "mio"];

let speaker = null;
let reader = null;
let stage = "エンジンの読み込み";

function post(message) {
  window.webkit.messageHandlers.koe.postMessage(message);
}

async function fetchBytes(path) {
  const response = await fetch(path);
  if (!response.ok) throw new Error("ファイルを読めませんでした");
  return new Uint8Array(await response.arrayBuffer());
}

async function ensureReader() {
  if (reader) return reader;
  stage = "読み判定モデルの読み込み";
  const [model, words] = await Promise.all([
    fetchBytes("../models/chibi-yomi-int4.gguf"),
    fetch("../models/words.tsv").then((r) => r.text()),
  ]);
  stage = "読み判定の初期化";
  reader = await loadYomi(model, { words });
  return reader;
}

async function ensureSpeaker() {
  if (speaker) return speaker;
  stage = "音声モデルの読み込み";
  const [bytes, yomi] = await Promise.all([
    fetchBytes("../models/chibi-tts-int4.gguf"),
    ensureReader(),
  ]);
  stage = "音声エンジンの初期化";
  speaker = await loadTts(bytes, { reader: yomi });
  return speaker;
}

function pitchShift(audio, semitones) {
  if (!semitones) return audio;
  const factor = Math.pow(2, semitones / 12);
  const length = Math.floor(audio.length / factor);
  const out = new Float32Array(length);
  for (let i = 0; i < length; i++) {
    const pos = i * factor;
    const j = Math.floor(pos);
    const frac = pos - j;
    const next = j + 1 < audio.length ? audio[j + 1] : audio[j];
    out[i] = audio[j] * (1 - frac) + next * frac;
  }
  return out;
}

function wavBase64(audio, sampleRate) {
  const buffer = new ArrayBuffer(44 + audio.length * 2);
  const view = new DataView(buffer);
  const writeText = (offset, text) => {
    for (let i = 0; i < text.length; i++) view.setUint8(offset + i, text.charCodeAt(i));
  };
  writeText(0, "RIFF");
  view.setUint32(4, 36 + audio.length * 2, true);
  writeText(8, "WAVEfmt ");
  view.setUint32(16, 16, true);
  view.setUint16(20, 1, true);
  view.setUint16(22, 1, true);
  view.setUint32(24, sampleRate, true);
  view.setUint32(28, sampleRate * 2, true);
  view.setUint16(32, 2, true);
  view.setUint16(34, 16, true);
  writeText(36, "data");
  view.setUint32(40, audio.length * 2, true);
  for (let i = 0; i < audio.length; i++) {
    const value = Math.max(-1, Math.min(1, audio[i]));
    view.setInt16(44 + i * 2, Math.round(value * 32767), true);
  }
  const bytes = new Uint8Array(buffer);
  let binary = "";
  for (let i = 0; i < bytes.length; i += 0x8000) {
    binary += String.fromCharCode(...bytes.subarray(i, i + 0x8000));
  }
  return btoa(binary);
}

async function handle(command) {
  const { id, type } = command;
  try {
    if (type === "init") {
      const ready = await ensureSpeaker();
      post({ id, type: "ready", voices: ready.voices });
    } else if (type === "speak") {
      const text = String(command.text ?? "").trim();
      if (!text) throw new Error("読み上げる文章が空でした");
      const voice = VOICES.includes(command.voice) ? command.voice : "mio";
      const ready = await ensureSpeaker();
      stage = "音声の生成";
      const pitch = command.pitch ?? 0;
      const factor = Math.pow(2, pitch / 12);
      const speed = (command.speed ?? 1) / factor;
      const { audio, sampleRate } = ready.speak(text, { voice, speed });
      if (!audio || audio.length === 0) throw new Error("音声が空でした");
      const shifted = pitchShift(audio, pitch);
      post({
        id,
        type: "audio",
        wav: wavBase64(shifted, sampleRate),
        seconds: shifted.length / sampleRate,
      });
    } else {
      stage = "音声の生成";
      throw new Error("対応していない操作でした");
    }
  } catch (error) {
    post({ id, type: "error", stage, message: `${stage}に失敗しました` });
  }
}

// Swift側からはJSONをbase64で渡す
window.koeCommand = (base64) => {
  const json = decodeURIComponent(escape(atob(base64)));
  handle(JSON.parse(json));
};

post({ id: "boot", type: "boot" });
