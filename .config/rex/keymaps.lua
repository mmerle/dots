rex.bind("cmd+shift+r", "session.rename")

local layout_key = "cmd+shift+l"
rex.mode("layout", { exclusive = true })
rex.bind(layout_key, "client.mode.enter", { name = "layout" })
rex.bind("layout/" .. layout_key, "client.mode.exit")
rex.bind("layout/=", "pane.balance")

for key, direction in pairs({ h = "left", j = "down", k = "up", l = "right" }) do
  rex.bind("layout/" .. key, "pane.resize", { direction = direction })
  rex.bind("layout/shift+" .. key, "pane.move", { direction = direction })
end
