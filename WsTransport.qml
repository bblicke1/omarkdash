import QtQuick
import QtWebSockets

// The only file that imports QtWebSockets (qt6-websockets). Engine loads it
// through a Loader, so on a system without that package this file fails to
// load and the engine falls back to HTTP polling instead of the whole widget
// failing.
Item {
  id: root
  visible: false

  property string url: ""
  property bool active: false
  readonly property bool isOpen: socket.status === WebSocket.Open

  signal message(string text)
  signal opened()
  // error: true for a failed connect/transport error, false for a clean close.
  signal ended(bool error)

  WebSocket {
    id: socket
    url: root.url
    active: root.active && root.url !== ""
    onTextMessageReceived: function(text) { root.message(text) }
    onStatusChanged: {
      if (socket.status === WebSocket.Open) root.opened()
      else if (socket.status === WebSocket.Error) root.ended(true)
      else if (socket.status === WebSocket.Closed) root.ended(false)
    }
  }
}
