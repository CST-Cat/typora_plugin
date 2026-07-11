#!/usr/bin/env node
"use strict"

const fs = require("node:fs")
const path = require("node:path")

const MARKER = "typora-plugin-macos-loader"
const MARKER_PATTERN = new RegExp(
  `<script\\b(?=[^>]*\\bid\\s*=\\s*(["'])${MARKER}\\1)[^>]*>[\\s\\S]*?<\\/script>[ \\t]*(?:\\r?\\n)?`,
  "gi",
)

function removeMarker(text) {
  return text.replace(MARKER_PATTERN, "")
}

function loaderTag(loader) {
  const loaderJs = JSON.stringify(loader)
  return `<script id="${MARKER}">;(()=>{const s=document.createElement("script");s.src=${loaderJs}+((${loaderJs}.includes("?")?"&":"?")+"v="+Date.now());s.defer=true;s.onerror=()=>console.error("[typora-plugin] Typora Plugin loader failed: "+s.src);document.head.appendChild(s)})();</script>`
}

function atomicWrite(file, text) {
  const stat = fs.statSync(file)
  const temporary = path.join(path.dirname(file), `.${path.basename(file)}.typora-plugin-${process.pid}.tmp`)
  try {
    fs.writeFileSync(temporary, text, { encoding: "utf-8", mode: stat.mode })
    fs.chmodSync(temporary, stat.mode)
    fs.renameSync(temporary, file)
  } finally {
    fs.rmSync(temporary, { force: true })
  }
}

function install(loaderFile, targets) {
  for (const target of targets) {
    let text = fs.readFileSync(target, "utf-8")
    const backup = `${target}.typora-plugin.bak`
    if (!fs.existsSync(backup)) fs.copyFileSync(target, backup)

    const newline = text.includes("\r\n") ? "\r\n" : "\n"
    const loader = path.relative(path.dirname(target), loaderFile).split(path.sep).join("/")
    const tag = loaderTag(loader)
    text = removeMarker(text)

    const head = /<\/head\s*>/i.exec(text)
    const body = head ? null : /<\/body\s*>/i.exec(text)
    const closing = head || body
    if (closing) {
      text = `${text.slice(0, closing.index)}${tag}${newline}${text.slice(closing.index)}`
    } else {
      const separator = !text || text.endsWith("\n") || text.endsWith("\r") ? "" : newline
      text = `${text}${separator}${tag}${newline}`
    }

    atomicWrite(target, text)
  }
}

function remove(targets) {
  for (const target of targets) {
    const text = fs.readFileSync(target, "utf-8")
    const cleaned = removeMarker(text)
    if (cleaned !== text) atomicWrite(target, cleaned)
  }
}

function usage() {
  return "Usage: inject-loader.js install --loader LOADER TARGET... | remove TARGET..."
}

function main(argv = process.argv.slice(2)) {
  const [command, ...args] = argv
  if (command === "install") {
    const loaderFlag = args.indexOf("--loader")
    if (loaderFlag < 0 || !args[loaderFlag + 1]) throw new Error(usage())
    const loaderFile = path.resolve(args[loaderFlag + 1])
    const targets = args.filter((_, index) => index !== loaderFlag && index !== loaderFlag + 1)
    if (targets.length === 0) throw new Error(usage())
    install(loaderFile, targets)
    return
  }
  if (command === "remove" && args.length > 0) {
    remove(args)
    return
  }
  throw new Error(usage())
}

if (require.main === module) {
  try {
    main()
  } catch (error) {
    console.error(error.message)
    process.exitCode = 1
  }
}

module.exports = { atomicWrite, install, loaderTag, main, remove, removeMarker }
