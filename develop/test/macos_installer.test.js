const assert = require("node:assert/strict")
const { execFile } = require("node:child_process")
const fsp = require("node:fs/promises")
const os = require("node:os")
const path = require("node:path")
const { promisify } = require("node:util")
const { afterEach, describe, it } = require("node:test")

const execFileAsync = promisify(execFile)
const root = path.resolve(__dirname, "../..")
const injector = path.join(root, "plugin/macos/inject-loader.js")
const loaderSource = path.join(root, "plugin/macos/loader.js")
const bundleEntrySource = path.join(root, "plugin/macos/bundle-entry.js")

describe("macOS installer utilities", () => {
  let tmp

  afterEach(async () => {
    if (tmp) await fsp.rm(tmp, { recursive: true, force: true })
    tmp = null
  })

  it("installs and removes one loader marker without changing inline HTML", async () => {
    tmp = await fsp.mkdtemp(path.join(os.tmpdir(), "typora-plugin-injector-"))
    const loader = path.join(tmp, "plugin/macos/loader.js")
    const target = path.join(tmp, "TypeMark/index.html")
    const original = '<html><head><meta name="keep" content="yes"></head><body><main>Typora</main></body></html>'
    await fsp.mkdir(path.dirname(loader), { recursive: true })
    await fsp.mkdir(path.dirname(target), { recursive: true })
    await fsp.writeFile(loader, "// loader", "utf-8")
    await fsp.writeFile(target, original, { encoding: "utf-8", mode: 0o640 })

    const installArgs = [injector, "install", "--loader", loader, target]
    await execFileAsync(process.execPath, installArgs)
    await execFileAsync(process.execPath, installArgs)

    const installed = await fsp.readFile(target, "utf-8")
    assert.equal((installed.match(/id="typora-plugin-macos-loader"/g) || []).length, 1)
    assert.match(installed, /<meta name="keep" content="yes">/)
    assert.match(installed, /<main>Typora<\/main>/)
    assert.equal(await fsp.readFile(`${target}.typora-plugin.bak`, "utf-8"), original)
    assert.equal((await fsp.stat(target)).mode & 0o777, 0o640)

    await execFileAsync(process.execPath, [injector, "remove", target])
    assert.equal(await fsp.readFile(target, "utf-8"), original)
  })

  it("guards both loader and bundle entry against duplicate startup", async () => {
    const [loader, bundleEntry] = await Promise.all([
      fsp.readFile(loaderSource, "utf-8"),
      fsp.readFile(bundleEntrySource, "utf-8"),
    ])
    assert.match(loader, /__TP_MACOS_LOADER_STARTED__/)
    assert.match(bundleEntry, /__TP_MACOS_BUNDLE_ENTRY_STARTED__/)
  })
})
