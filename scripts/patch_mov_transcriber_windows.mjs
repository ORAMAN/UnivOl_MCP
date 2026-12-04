import { readFile, writeFile } from "node:fs/promises";

const root = new URL("../media_server/", import.meta.url);
const transcribeUrl = new URL("src/transcribe.ts", root);
const setupUrl = new URL("src/setup.ts", root);

let transcribe = (await readFile(transcribeUrl, "utf8")).replace(/\r\n/g, "\n");
const start = transcribe.indexOf("async function findWhisperBinary(): Promise<string> {");
const nextFunction = transcribe.indexOf("function findModelPath", start);
if (start < 0 || nextFunction < 0) {
  if (!transcribe.includes("WHISPER_BINARY_PATH")) {
    throw new Error("Could not locate findWhisperBinary()/findModelPath() in upstream src/transcribe.ts");
  }
} else {
  const replacement = [
    "async function findWhisperBinary(): Promise<string> {",
    "  const configured = process.env.WHISPER_BINARY_PATH?.trim();",
    "  if (configured) {",
    "    if (existsSync(configured)) return configured;",
    "    throw new Error('WHISPER_BINARY_PATH does not exist: ' + configured);",
    "  }",
    "",
    '  const candidates = ["whisper-cli", "whisper", "whisper-cpp"];',
    '  const locator = process.platform === "win32" ? "where.exe" : "which";',
    "  for (const bin of candidates) {",
    "    try {",
    "      const { stdout } = await execFileAsync(locator, [bin]);",
    "      const found = stdout.split(/\\r?\\n/).map((value) => value.trim()).find(Boolean);",
    '      if (found) return process.platform === "win32" ? found : bin;',
    "    } catch {",
    "      // not found",
    "    }",
    "  }",
    "  throw new Error(",
    '    "whisper-cli not found. Install whisper.cpp and add whisper-cli to PATH, " +',
    '      "or set WHISPER_BINARY_PATH to the full path of whisper-cli.exe."',
    "  );",
    "}",
  ].join("\n");
  transcribe = transcribe.slice(0, start) + replacement + "\n\n" + transcribe.slice(nextFunction);
  await writeFile(transcribeUrl, transcribe, "utf8");
}

let setup = (await readFile(setupUrl, "utf8")).replace(/\r\n/g, "\n");
setup = setup.replace(
  'const MODELS_DIR = join(dirname(fileURLToPath(import.meta.url)), "..", "models");',
  'const MODELS_DIR = process.env.WHISPER_MODELS_DIR || join(dirname(fileURLToPath(import.meta.url)), "..", "models");'
);
setup = setup.replace(
  '    await execFileAsync("which", [name]);',
  '    if (name === "whisper-cli" && process.env.WHISPER_BINARY_PATH) return existsSync(process.env.WHISPER_BINARY_PATH);\n' +
  '    const locator = process.platform === "win32" ? "where.exe" : "which";\n' +
  '    await execFileAsync(locator, [name]);'
);
if (!setup.includes('process.platform === "win32" ? "where.exe" : "which"')) {
  throw new Error("Could not patch binaryExists() in upstream src/setup.ts");
}
await writeFile(setupUrl, setup, "utf8");
console.log("mov-transcriber-mcp patched for Windows (where.exe / WHISPER_BINARY_PATH).");
