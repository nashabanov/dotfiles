---@diagnostic disable-next-line: undefined-global -- Rex provides this API at startup.
local rex = rex

rex.bind("ctrl+[KeyH]", "pane.focus", { direction = "left" })
rex.bind("ctrl+[KeyJ]", "pane.focus", { direction = "down" })
rex.bind("ctrl+[KeyK]", "pane.focus", { direction = "up" })
rex.bind("ctrl+[KeyL]", "pane.focus", { direction = "right" })

rex.bind("ctrl+s", "pane.split", { direction = "right" })
rex.bind("ctrl+v", "pane.split", { direction = "down" })
rex.bind("ctrl+q", "pane.close")

rex.bind("ctrl+shift+h", "pane.resize", { direction = "left", amount = 3 })
rex.bind("ctrl+shift+j", "pane.resize", { direction = "down", amount = 3 })
rex.bind("ctrl+shift+k", "pane.resize", { direction = "up", amount = 3 })
rex.bind("ctrl+shift+l", "pane.resize", { direction = "right", amount = 3 })

rex.bind("ctrl+z", "pane.zoom")
