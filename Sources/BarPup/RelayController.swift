import AppKit

extension Desktop {
    @objc func beginRelay() { toggleRelay() }

    func toggleRelay() {
        guard !bar.busy else { return }
        if mode == .relay { cancelRelay(); return }
        startRelay()
    }

    func cancelRelay() {
        guard mode == .relay, !bar.busy else { return }
        clearTransfer()
        if delivery != nil {
            if reduced { stop() }
            else { delivery?.cancel(at:now) }
            return
        }
        guard !reduced, let relay else { stop(); return }
        guard relay.recall == nil else { return }
        buttons.hide()
        voice.stop()
        let t = now
        if runners.isEmpty { runners = [relay] }
        chooser = nil
        for i in runners.indices { runners[i].callHome(at:t) }
    }

    func relayBoard(_ layout: BarMap) -> RelayBoard {
        RelayBoard(layout,width:mainFrame.width,notch:playScreen.flatMap { RelayBoard.notch(on:$0) })
    }

    func missRelay(_ reason: String) {
        let screen = playScreen
        stop()
        playScreen = screen
        signalMiss(reason)
    }

    // A fullscreen bar can slide out while the dogs run. Release all hit
    // regions and finish against the last verified strip. A hidden position
    // is never passed to the native backend.
    func parkRow() {
        buttons.hide()
        rowParked = true
        if runners.isEmpty {
            captureTask?.cancel()
            captureTask = nil
            chooser = nil
            transfer = nil
        } else {
            chooser?.abandonPress()
        }
    }

    // A changed neighbour is harmless during a run. A new owner, slot or
    // primary copy for a chosen icon invalidates the whole uncommitted batch.
    func refreshBoard(_ fresh: BarMap, at t: Double) {
        guard let chooser else { return }
        let board = relayBoard(fresh)
        if board != chooser.board {
            guard chooser.pressed == nil else { missRelay("图标位置变了，未隐藏"); return }
            if runners.isEmpty {
                arm(fresh,at:t)
                return
            }
        }
        guard targets.allSatisfy({ target in
            board.preserves(target.mark,from:chooser.board) &&
                fresh.entry(for:target.mark)?.storageIdentity == target.storageKey
        }) else { missRelay("图标位置变了，未隐藏"); return }
        rowParked = false
        layout = fresh
    }

    private func store() {
        guard let fresh = bar.handoffMap(on:playScreen), let board = chooser?.board else {
            missRelay("菜单栏位置变了，未隐藏")
            return
        }
        let live = relayBoard(fresh)
        var entries = [BarEntry]()
        var breeds = [BarEntry.Identity:Int]()
        for dog in runners {
            guard let target = dog.round?.target, var entry = fresh.entry(for:target.mark),
                  entry.storageIdentity == target.storageKey, live.preserves(target.mark,from:board),
                  breeds[entry.storageIdentity] == nil else {
                missRelay("图标位置变了，未隐藏")
                return
            }
            entry.icon = target.icon
            entry.background = transfer?.active.tile(for:entry.frame)
            entries.append(entry)
            breeds[entry.storageIdentity] = dog.breed
        }
        guard let first = entries.first else { stop(); return }
        layout = fresh
        mode = .idle
        storing = first.identity
        buttons.hide()
        voice.stop()
        if transfer != nil, trail.surface != nil {
            trail.paint(time:now)
            trail.surface?.display()
        }
        let epoch = generation
        bar.hide(entries,on:playScreen) { [weak self] error in
            guard let self, self.generation == epoch else { return }
            self.layout = self.bar.playMap(on:self.playScreen) ?? fresh
            if let error { self.missRelay(error); return }
            let hidden = Set(self.bar.tuckedItems().map(\.identity))
            self.coats.merge(breeds) { _, new in new }
            self.coats = self.coats.filter { hidden.contains($0.key) }
            self.stop()
            self.play("Tink")
        }
    }

    enum PlayInput { case down, drag, up }

    func playInput(_ event: PlayInput, at point: CGPoint) {
        guard mode == .relay, var game = chooser else { return }
        let t = now
        if event != .drag {
            guard let fresh = bar.playMap(on:playScreen) else { missRelay("请保持菜单栏可见"); return }
            refreshBoard(fresh,at:t)
            guard let updated = chooser, updated.board == game.board else { return }
            game = updated
            lastScan = t
        }
        switch event {
        case .down:
            guard let mark = game.board.station(at:point), !assigned.contains(mark.id),
                  layout?.entry(for:mark) != nil, transfer == nil || transfer?.icons[mark.id] != nil else { return }
            game.press(point)
            if game.pressed != nil { play("Pop") }
        case .drag:
            game.drag(point)
        case .up:
            // Closely spaced clicks get separate launch frames so the dogs
            // don't occupy the same pixels as they leave the kennel.
            let start = max(t,(runners.last?.round?.start ?? (t-1))+0.16)
            game.release(point,now:start) { mark in
                let entry = self.layout?.entry(for:mark)
                return Target(mark:mark,icon:self.transfer?.icons[mark.id]?.glyph ?? entry?.icon ?? NSImage(),
                              storageKey:entry?.storageIdentity)
            }
            if let round = game.round, let layout, let entry = layout.entry(for:round.target.mark) {
                if let display = playScreen?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID,
                   display != CGMainDisplayID(), entry.primaryWindow == nil {
                    missRelay("请显示主屏菜单栏后重试")
                    return
                }
                runners.append(game)
                voice.stop()
                if !testing && !reduced && UserDefaults.standard.bool(forKey:"sound") {
                    voice.bark(breed:game.breed)
                }
                let used = Set(runners.suffix(5).map(\.breed))
                let breed = (0..<6).filter { !used.contains($0) }.randomElement() ?? 0
                game = Relay(board:game.board,breed:breed,readyAt:game.readyAt)
            }
        }
        chooser = game
        previousCount = eventCount()
        activity = t
        if !testing { trail.paint(time:t) }
    }

    func stepRelay(_ input: Signal, at t: Double) {
        if relay?.recall != nil {
            if runners.allSatisfy({ t >= ($0.recall?.end ?? 0) }) { stop() }
            return
        }
        if !input.escape && input.interrupt && NSEvent.pressedMouseButtons != 0 &&
            layout?.control.contains(input.point) == true {
            // The real status button handles mouse-up. Do not toggle twice.
            return
        }
        if input.point != lastSignal.point { activity = t }
        if delivery != nil { stepDelivery(input,at:t); return }
        guard !bar.busy else { stop(); return }
        if input.escape || input.interrupt { cancelRelay(); return }
        if runners.isEmpty && chooser?.pressed == nil && (t-activity >= 20 || t-changedAt >= 90) {
            stop()
            return
        }
        if returnPicker.isVisible { return }
        if chooser == nil {
            guard t-changedAt < 8 else { stop(); return }
            guard t-lastScan >= 0.12 else { return }
            lastScan = t
            guard let visible = bar.playMap(on:playScreen) else { return }
            arm(visible,at:t)
        }
        guard let game = chooser else { return }
        if game.board.stations.isEmpty {
            missRelay("当前菜单栏没有可隐藏的应用图标")
            return
        }
        if captureTask != nil {
            guard t-captureStarted < 7 else { missRelay("未及时取得原图，已取消收纳"); return }
            for i in runners.indices { runners[i].waitForArtwork(at:t,reduced:reduced) }
        }
        if !runners.isEmpty {
            var finished = true
            for dog in runners {
                guard let round = dog.round else { return }
                if t < (reduced ? round.start+0.85 : round.end) { finished = false }
                if !reduced && t >= round.trip.rip && playedRips.insert(round.target.mark.id).inserted {
                    play("Glass")
                }
            }
            if finished && game.pressed == nil && !buttons.isTracking {
                buttons.hide()
                store()
                return
            }
        }
        if t-lastScan >= 0.20 {
            guard let fresh = bar.playMap(on:playScreen) else {
                parkRow()
                lastScan = t
                return
            }
            refreshBoard(fresh,at:t)
            lastScan = t
        }
        if chooser?.pressed == nil && !buttons.isTracking { chooser?.point(input.point) }
        if runners.isEmpty {
            let beat = max(0,Int((t-game.readyAt)/Relay.barkInterval))
            if beat != barkIndex {
                barkIndex = beat
                if !testing && !reduced && UserDefaults.standard.bool(forKey:"sound") {
                    voice.bark(breed:game.breed)
                }
            }
        }
    }

    func showButtons() {
        guard let chooser, !rowParked else { return }
        // Claimed slots still consume clicks, so a double click can't reach
        // the application hidden underneath. playInput deduplicates them.
        let frames = chooser.board.stations.filter {
            layout?.entry(for:$0) != nil && (transfer == nil || transfer?.icons[$0.id] != nil)
        }.map(\.frame)
        buttons.show(frames:frames,mainFrame:mainFrame)
    }
}
