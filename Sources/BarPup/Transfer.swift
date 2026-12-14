import AppKit

extension Desktop {
    func arm(_ map: BarMap, at t: Double, retry: Int = 0) {
        captureTask?.cancel()
        captureTask = nil
        transfer = nil
        rowParked = false
        layout = map
        let board = relayBoard(map)
        chooser = Relay(board:board,breed:chooser?.breed ?? Int.random(in:0..<6),readyAt:t)
        guard !board.stations.isEmpty, let capture, let screen = playScreen else { return }
        guard let region = BarRegion(screen:screen,map:map,targets:board.stations,
                                     extractIcons:true) else {
            missRelay("菜单栏布局已改变，请重试")
            return
        }
        let epoch = generation
        let overlay = trail.surface.map { CGWindowID($0.windowNumber) }
        captureStarted = t
        captureTask = Task { [weak self] in
            let result = await capture([region],overlay)
            guard let self, self.generation == epoch, !Task.isCancelled else { return }
            self.captureTask = nil
            let current = self.bar.playMap(on:screen)
            if current == nil {
                self.parkRow()
                if self.runners.isEmpty { return }
            }
            let fresh = current.map(self.relayBoard)
            // Starting ScreenCaptureKit can add a privacy indicator and
            // reflow the row. Resample its new coordinates before accepting.
            if let current, fresh != board {
                self.refreshBoard(current,at:self.now)
                guard self.generation == epoch, !self.runners.isEmpty else { return }
                // A neighbour changed mid-read. Don't throw away the clicked
                // windows or continue with placeholders. Read the new row.
                self.arm(current,at:self.now,retry:retry)
                return
            }
            guard let result else {
                if let current, retry == 0 && !self.testing && CGPreflightScreenCaptureAccess() {
                    self.arm(current,at:self.now,retry:1)
                } else {
                    self.missRelay("无法读取菜单栏原图，请检查屏幕录制权限")
                }
                return
            }
            for i in self.runners.indices {
                guard let mark = self.runners[i].round?.target.mark,
                      let icon = result.icons[mark.id]?.glyph else {
                    self.missRelay("无法读取所选图标，已取消收纳")
                    return
                }
                self.runners[i].setArtwork(icon)
            }
            self.transfer = result
        }
    }

    func clearTransfer() {
        captureTask?.cancel()
        captureTask = nil
        rowParked = false
        transfer = nil
    }
}
