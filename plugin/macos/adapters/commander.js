const original = require("../../commander/index.js")
const CommanderPlugin = original.plugin

const MACOS_TERMINAL_BUILTIN = {
  name: "macOS Terminal",
  disable: false,
  shell: "zsh",
  cmd: "cd $d && open -a Terminal .",
}

const withMacosBuiltins = (builtins) => {
  const source = Array.isArray(builtins) ? builtins : []
  const hasTerminal = source.some(item =>
    item?.shell === MACOS_TERMINAL_BUILTIN.shell &&
    item?.cmd === MACOS_TERMINAL_BUILTIN.cmd,
  )
  return hasTerminal ? source : [source[0], MACOS_TERMINAL_BUILTIN, ...source.slice(1)].filter(Boolean)
}

class MacosCommanderPlugin extends CommanderPlugin {
  builtinManager = (() => {
    const validItems = withMacosBuiltins(this.config.BUILTIN)
      .filter(item => !item.disable && this.shellManager.hasShell(item.shell))

    return {
      getItems: () => validItems,
      findByName: name => validItems.find(item => item.name === name),
      buildDropdownOptions: () => validItems.map((item, index) => ({
        value: `builtin-${index}`,
        label: `[${item.shell}] ${item.name}`,
        shell: item.shell,
        cmd: item.cmd,
      })),
    }
  })()

  staticActions = (() => {
    const defaultAction = { act_name: this.i18n.t("act.toggle_panel"), act_value: "toggle_panel", act_hotkey: this.config.HOTKEY }
    const customActions = this.builtinManager.getItems()
      .filter(a => a.name && a.cmd)
      .map(a => ({ act_name: a.name, act_value: this.ACT_VALUE_PREFIX + a.name, act_hotkey: a.hotkey }))
    return [defaultAction, ...customActions]
  })()
}

module.exports = { ...original, plugin: MacosCommanderPlugin, withMacosBuiltins }
