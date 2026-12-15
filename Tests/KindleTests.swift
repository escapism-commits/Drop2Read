import AppKit
import FinderSync
import Vision

private struct TestFailure: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

private func expect(_ condition: Bool, _ message: String) throws {
    guard condition else { throw TestFailure(message: message) }
}

private func expectRejected(_ operation: () throws -> Void) throws {
    do {
        try operation()
    } catch {
        return
    }
    throw TestFailure(message: "Операция должна завершиться ошибкой")
}

private func makeFile(_ directory: URL, name: String, bytes: UInt64 = 1) throws -> URL {
    let url = directory.appendingPathComponent(name)
    guard FileManager.default.createFile(atPath: url.path, contents: nil) else {
        throw TestFailure(message: "Не удалось создать временный файл")
    }
    let file = try FileHandle(forWritingTo: url)
    defer { try? file.close() }
    try file.truncate(atOffset: bytes)
    return url
}

@main
@MainActor
struct KindleTests {
    static func main() throws {
        NSApplication.shared.appearance = NSAppearance(named: .aqua)
        let cases: [(String, (URL) throws -> Void)] = [
            ("Смена оформления, серые значки и центровка языков", systemAppearance),
            ("Сообщения о сбоях и частичной отправке RU/EN", sendNotices),
            ("Повторная проверка после выбора в Finder", recheckAfterFinder),
            ("Проверка адреса из хранилища и миграция", storedRecipient),
            ("Получатель при смене читалки и повторная отправка", queuedRecipient),
            ("Несохранённый адрес после смены языка", failedDraft),
            ("Независимые запросы Finder и очистка кеша", independentRequests),
            ("Поздний отчёт о доставке", lateReceipt),
            ("Пустое выделение", emptySelection),
            ("Поддерживаемые расширения файлов Kindle", supportedFiles),
            ("Блокировка неподдерживаемых форматов в Finder и перед отправкой", unsupportedFiles),
            ("Отклонение неподходящих файлов", invalidSelection),
            ("Ровно 18 МБ помещаются в одно письмо", acceptsByteLimit),
            ("Файл больше 18 МБ нельзя отправить даже частями", rejectsOversizedFile),
            ("Разбиение по размеру сохраняет порядок", splitsBySize),
            ("25 файлов помещаются, 26 разбиваются", splitsByCount),
            ("Повторная проверка изменившихся файлов", checksFreshFileSize),
            ("Адреса читалок Kindle", validatesReaderAddresses),
            ("Явно выбранная читалка по умолчанию", usesSelectedReader),
            ("Адрес отправки из меню Finder", usesRequestedReader),
            ("Статус нескольких писем", tracksDelivery),
            ("Отказ и противоречивые ответы Почты", mailSnapshots),
            ("Поздний отказ и совместимость истории", lateReports),
            ("История хранит результаты каждого письма после перезапуска", sendHistory),
            ("Настройки без вкладок и пустого места на двух языках", settingsOnly),
            ("Скользящий лимит истории по файлам и чтение старого архива", historyFileLimit),
            ("Совместимость группировки старых записей", groupedHistory),
            ("Порядок файлов, повторы и обновление статуса письма", historyFileOrder),
            ("Системный фон подсказок во всех темах", systemHelpBackground),
            ("Проверка расположена под полем отправителя", settingsLayout),
            ("Матча при любом прежнем выборе без перезаписи настроек", matchaOnly),
            ("Смена языка сохраняет активное окно", languageWindowFocus),
            ("Смена языка, сохранение, черновик и Finder", languageAndFinder),
            ("Центрирование адресов при просмотре и редактировании", addressAlignment),
            ("Искра в центре экрана во всех темах и на панели Finder", sparkIcon),
            ("Пять искр и отсутствие переключателя шапки на двух языках", headerIconLayout),
            ("Инструкция открывается из настроек на двух ширинах", guideDialog),
            ("Подключение отправителя и ошибки под адресными полями", senderConnectionFeedback),
            ("Ошибка отправителя исчезает, когда адрес снова доступен", senderConnectionRestoration),
            ("Удаление адреса Kindle из выпадающего списка", kindleAddressRemoval),
            ("Окно настроек поднимается при повторном открытии", settingsPresentation),
            ("Цвет и положение бегунка в обоих состояниях", toggleColors),
            ("Цвет сегмента, ссылки и бегунка во всех темах", themeAccentColors),
            ("Ссылка внутри фразы в двух локализациях", inlineDonationLink),
            ("Автосохранение настроек без закрытия окна", settingsAutosave),
            ("Выбор сохранённого адреса Kindle и добавление нового", readerList),
            ("Прокрутка адресов Kindle и кнопка «Добавить адрес Kindle»", readerListLayout),
            ("Оформление и действия меню адресов", addressMenuStyle),
            ("Выбор из нативного меню отправителей", senderList),
            ("Загрузка адресов отмечена прямо в поле отправителя", senderLoadingState),
            ("Список отправителей обновляется после возврата из настроек macOS", senderRefreshAfterSettings),
            ("Ввод нового адреса Kindle и подсветка ошибки", kindleAddressEntry),
            ("Место для QR-кода внизу настроек", donationFooterLayout),
            ("Чтение QR со звёздами из PNG и окна настроек", donationQRRendering),
            ("QR-код и ссылка Boosty открывают одну страницу доната", donationLinks),
            ("Резервный выбор после удаления читалки", fallsBackToFirstReader),
            ("Сохранение списка и выбора читалки в JSON", preservesReaderSettings),
            ("Передача запроса Finder с читалкой и разбиением", roundTripsFinderRequest),
            ("Finder делит книги по основной команде и показывает количество писем", finderSplitCommand),
            ("Меню Finder содержит только команду отправки", finderMenuActions),
            ("Finder сохраняет тег команды при копировании пункта меню", routesCopiedFinderMenuItem),
            ("Совместимость со старыми запросами Finder", consumesLegacyRequest),
            ("Просроченный запрос Finder не обрабатывается", rejectsStaleRequest),
            ("Finder отклоняет запрос вне каталога", rejectsForeignRequest)
        ]

        var failures = 0
        for (name, test) in cases {
            let directory = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString, isDirectory: true)
            do {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
                defer { try? FileManager.default.removeItem(at: directory) }
                try test(directory)
                print("PASS \(name)")
            } catch {
                failures += 1
                let message = "FAIL \(name) — \(error.localizedDescription)\n"
                FileHandle.standardError.write(Data(message.utf8))
            }
        }

        print("Пройдено \(cases.count - failures) из \(cases.count)")
        if failures > 0 { exit(1) }
    }

    private static func matchaOnly(_ directory: URL) throws {
        let suite = "KindleTests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        try expect(!KindleTheme.selectionEnabled && KindleTheme.current == .matcha,
                   "До загрузки предпочтений нужна Матча")
        for value in KindleTheme.allCases.map(\.rawValue) + ["unknown"] {
            defaults.set(value, forKey: "KindleTheme")
            for _ in 0..<2 {
                let active = KindleTheme.load(from: defaults)
                try expect(active == .matcha && active.icon.isValid, "После запуска нужна Матча")
                active.save(to: defaults)
                try expect(defaults.string(forKey: "KindleTheme") == value, "Потерян прежний выбор темы")
            }
        }
    }

    private static func languageWindowFocus(_ directory: URL) throws {
        let saved = AppLanguage.current
        defer { AppLanguage.current = saved }
        AppLanguage.current = .russian
        func makeSettings(_ previous: KindleSettingsWindow? = nil) -> KindleSettingsWindow {
            KindleSettingsWindow(readers: KindleReaders(devices: []), senderAddress: "sender@example.com",
                                 closesMail: true, replacing: previous)
        }
        var controller = makeSettings()
        guard let window = controller.window else { throw TestFailure(message: "Нет окна настроек") }
        window.animationBehavior = .none
        controller.show()
        window.setFrameOrigin(NSPoint(x: window.frame.minX + 16, y: window.frame.minY + 10))
        let frame = window.frame
        let key = window.isKeyWindow
        for language in [AppLanguage.english, .russian] {
            guard let picker = window.contentView?.subviews.flatMap(\.subviews)
                .first(where: { $0.identifier?.rawValue == "LanguageTabs" }) as? NSSegmentedControl,
                  let index = AppLanguage.allCases.firstIndex(of: language) else {
                throw TestFailure(message: "Нет выбора языка")
            }
            controller.onLanguageChange = { selected in
                AppLanguage.current = selected
                controller = makeSettings(controller)
                controller.show()
            }
            picker.selectedSegment = index
            _ = picker.sendAction(picker.action, to: picker.target)
            try expect(AppLanguage.current == language && KindleTheme.current == .matcha &&
                       controller.window === window && window.delegate === controller &&
                       window.isVisible && (!key || window.isKeyWindow) && window.frame.minX == frame.minX &&
                       window.level == .normal, "При смене языка должны сохраняться окно, фокус и Матча")
        }
        var closed = false
        controller.onClose = { closed = true }
        controller.close()
        try expect(closed && !window.isVisible, "Окно должно закрываться сразу после смены языка")
    }

    private static func languageAndFinder(_ directory: URL) throws {
        defer { AppLanguage.current = .russian; KindleTheme.current = .matcha }
        let suite = "KindleTests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        try expect(AppLanguage.load(in: directory) == .russian && KindleTheme.load(from: defaults) == .matcha,
                   "По умолчанию должны быть выбраны русский и Matcha")
        let file = try makeFile(directory, name: "sample.txt", bytes: 42)
        let ru = KindleSettingsWindow(readers: KindleReaders(devices: []), senderAddress: "sender@example.com", closesMail: true)
        guard let content = ru.window?.contentView, let form = addressForm(in: content),
              let address = form.subviews.compactMap({$0 as? NSTextField}).first(where: {$0.isEditable}),
              let picker = content.subviews.flatMap({ $0.subviews }).first(where: { $0.identifier?.rawValue == "LanguageTabs" }) as? NSSegmentedControl else {
            throw TestFailure(message: "Нет переключателя языка")
        }
        try expect(!content.subviews.contains { $0 is NSPopUpButton } && picker.segmentCount == 2 &&
                   picker.trackingMode == .selectOne && picker.segmentDistribution == .fillEqually &&
                   picker.label(forSegment: 0) == "RU" && picker.label(forSegment: 1) == "ENG" &&
                   picker.toolTip(forSegment: 0) == "Русский" && picker.toolTip(forSegment: 1) == "English",
                   "Нужны два равных сегмента RU и ENG с полными названиями языков")
        _ = picker.sendAction(picker.action, to: picker.target)
        try expect(picker.isSelected(forSegment: 0) && !picker.isSelected(forSegment: 1),
                   "Текущий язык нельзя отключить повторным нажатием")
        address.stringValue = "draft@kindle.com"
        ru.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: address))
        var saved = false
        ru.onSaveReaders = { _ in saved = true }
        ru.onLanguageChange = { AppLanguage.current = $0 }
        picker.selectedSegment = 1
        _ = picker.sendAction(picker.action, to: picker.target)
        try expect(AppLanguage.current == .english, "English должен применяться сразу")
        try AppLanguage.current.save(in: directory)
        try expect(AppLanguage.load(in: directory) == .english, "Язык не сохранён")
        let en = KindleSettingsWindow(readers: KindleReaders(devices: []), senderAddress: "sender@example.com", closesMail: true)
        en.restoreViewState(from: ru)
        guard let window = en.window, let view = window.contentView, let fields = addressForm(in: view),
              let guide = view.subviews.compactMap({$0 as? NSButton}).first(where: {$0.title == "How do I use the extension?"}),
              let palette = view.subviews.first(where: {$0.identifier?.rawValue == "AppearanceRows"}) else {
            throw TestFailure(message: "Не найден английский интерфейс")
        }
        try expect(!saved && fields.subviews.compactMap({ $0 as? NSTextField }).contains {
            $0.accessibilityLabel() == "Kindle address" && $0.stringValue == "draft@kindle.com"
        }, "Переключение языка не должно терять или сохранять черновик")
        try expect(window.title == "Send to Kindle" && fields.subviews.compactMap({$0 as? NSButton}).contains {
            $0.toolTip?.contains("Amazon account") == true
        }, "Подсказки и заголовки должны переводиться при переключении")
        window.animationBehavior = .none
        window.orderFront(nil)
        defer { window.orderOut(nil) }
        guide.performClick(nil)
        guard let sheet = window.attachedSheet, let dialog = sheet.contentView,
              let scroll = dialog.subviews.compactMap({$0 as? NSScrollView}).first,
              let text = scroll.documentView?.subviews.compactMap({ $0 as? NSTextView }).first,
              let close = dialog.subviews.compactMap({$0 as? NSButton}).first else {
            throw TestFailure(message: "Нет английской инструкции")
        }
        try checkGuideAlignment(dialog, text, close)
        try expect(plainGuide(text.string).hasPrefix("About the extension\n") && plainGuide(text.string).contains("switch between them as needed") &&
                   plainGuide(text.string).contains("Limits") && !plainGuide(text.string).contains("Delivery status") && plainGuide(text.string).contains("control Mail") &&
                   plainGuide(text.string).contains("Add Mail Account…") && plainGuide(text.string).contains("up to \(KindleSelection.maxAttachments) files") &&
                   plainGuide(text.string).contains("over \(KindleSelection.maxMegabytes) MB") && !plainGuide(text.string).contains("Почт") &&
                   close.accessibilityLabel() == "Close", "Инструкция и закрытие должны быть на английском")
        sheet.animationBehavior = .none
        close.performClick(nil)
        let removal = KindleSettingsWindow.kindleRemovalAlert(for: "reader@kindle.com")
        try expect(removal.messageText == "Remove Kindle address?" &&
                   removal.informativeText == "reader@kindle.com will be removed from your list of Kindles." &&
                   removal.buttons.map { $0.title } == ["Cancel", "Remove"],
                   "Диалог удаления должен учитывать язык")
        guard let englishTabs = palette.subviews.first(where: { $0.identifier?.rawValue == "LanguageTabs" }) as? NSSegmentedControl,
              let russianRow = picker.superview, let ruWindow = ru.window else {
            throw TestFailure(message: "Нет строки языка")
        }
        try expect(!englishTabs.isSelected(forSegment: 0) && englishTabs.isSelected(forSegment: 1),
                   "Активный сегмент должен соответствовать языку")
        for (host, row, languages) in [(window, palette, englishTabs), (ruWindow, russianRow, picker)] {
            guard let root = host.contentView, let form = addressForm(in: root),
                  let languageLabel = row.subviews.compactMap({ $0 as? NSTextField }).first,
                  let switchRow = root.subviews.first(where: { $0.identifier?.rawValue == "CloseMailRow" }),
                  let field = form.subviews.compactMap({ $0 as? NSTextField }).first(where: {
                      ["Адрес Kindle", "Kindle address"].contains($0.stringValue)
                  }) else { throw TestFailure(message: "Нет заголовков настроек") }
            let footerLabels = root.subviews.flatMap { $0.subviews }.compactMap { $0 as? NSTextField }
            try expect(!footerLabels.contains { $0.stringValue.contains("SurfCoffee") } &&
                       !footerLabels.contains { $0.stringValue.contains("Boosty.") }, "Проверка текста поддержки на обоих языках")
            try expect(row.subviews.count == 2 && languageLabel.stringValue == (host === window ? "Language" : "Язык") &&
                       languageLabel.font == field.font && languageLabel.textColor == field.textColor &&
                       row.convert(languageLabel.frame, to: root).minX == form.convert(field.frame, to: root).minX,
                       "В строке оформления нужны только подпись языка и переключатель")
            let height = root.frame.height
            try expect(height == (host === window ? 499 : 501), "Окно должно стать ниже на 43 пункта")
            for width: CGFloat in [488,360,410,488] {
                host.setContentSize(NSSize(width: width, height: height))
                root.layoutSubtreeIfNeeded()
                let gap = switchRow.frame.minY + 3.5 - row.frame.maxY
                try expect((18...19).contains(gap) && row.frame.height == 30 &&
                           row.bounds.contains(languages.frame) && languages.frame.minX > languageLabel.frame.maxX &&
                           abs(languages.frame.midY - languageLabel.frame.midY) <= 0.5,
                           "Между автозакрытием Почты и выбором языка не должно быть пустой строки")
            }
        }
        try expect(MailDeliveryStatus.sent.title == "Sent" &&
                   MailDeliveryStatus.outbox.title == "Queued" && MailDeliveryStatus.notSent.title == "Not sent",
                   "Статусы текущей отправки должны переводиться")
        let split = FinderSendCommand(urls: Array(repeating: file, count: 26))
        try expect(split.title == "Send to Kindle (2 emails)",
                   "Число писем в английском меню Finder")
        en.onLanguageChange = { AppLanguage.current = $0 }
        englishTabs.selectedSegment = 0
        _ = englishTabs.sendAction(englishTabs.action, to: englishTabs.target)
        try expect(AppLanguage.current == .russian, "Вкладка RU должна вернуть русский")
        for language in [AppLanguage.english, .russian, .english, .russian] {
            try language.save(in: directory)
            AppLanguage.current = .load(in: directory)
            let command = FinderSendCommand(urls: [file])
            let menu = command.makeMenu(target: en, send: NSSelectorFromString("testSend:"), selectionTag: 1)
            try expect(menu.numberOfItems == 1 && menu.items[0].isEnabled &&
                       menu.items[0].title == (language == .russian ? "Отправить на Kindle" : "Send to Kindle"),
                       "В Finder должна оставаться одна команда на выбранном языке")
        }
    }

    private static func sparkIcon(_ directory: URL) throws {
        for theme in KindleTheme.allCases {
            let bitmap = NSBitmapImageRep(cgImage: KindleIcon.render(theme))
            func white(_ x: Int, _ y: Int) -> Bool {
                guard let pixel = bitmap.colorAt(x: x, y: 1023 - y)?.usingColorSpace(.sRGB) else { return false }
                return min(pixel.redComponent, pixel.greenComponent, pixel.blueComponent, pixel.alphaComponent) > 0.96
            }
            try expect(white(300, 537) && white(512, 252) && white(512, 798) && white(512, 537),
                       "Сохраняются корпус и белый центр искры")
            for sign in [-1, 1] {
                try expect(white(512 + sign * 88, 537) && white(512, 537 + sign * 88) &&
                           !white(512 + sign * 118, 537) && !white(512, 537 + sign * 118) &&
                           !white(512 + sign * 44, 537 + sign * 44),
                           "У искры четыре узких луча с радиусом 112 и вогнутые стороны")
            }
            for y in [656, 584, 512, 440] {
                try expect(!white(395, y), "На экране не должно остаться прежних строк")
            }
        }
        let icon = KindleGlyph.toolbarImage
        guard let data = icon.tiffRepresentation, let rep = NSBitmapImageRep(data: data) else {
            throw TestFailure(message: "Не удалось отрисовать значок Finder")
        }
        let x = rep.pixelsWide / 2, y = rep.pixelsHigh / 2
        try expect(icon.isTemplate && (rep.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.8 &&
                   (rep.colorAt(x: x / 2, y: y)?.alphaComponent ?? 1) < 0.1,
                   "В Finder нужна одноцветная искра без фоновой плитки")
    }

    private static func headerIconLayout(_ directory: URL) throws {
        defer { AppLanguage.current = .russian }
        for language in AppLanguage.allCases {
            AppLanguage.current = language
            try checkHeaderIcon()
        }
    }

    private static func checkHeaderIcon() throws {
        let controller = KindleSettingsWindow(readers: KindleReaders(devices: []), senderAddress: "", closesMail: false)
        guard let window = controller.window, let content = window.contentView,
              let header = content.subviews.first(where: { $0.identifier?.rawValue == "HeaderBackground" }),
              let link = content.subviews.compactMap({ $0 as? NSButton }).first(where: { $0.title == localized("Как пользоваться расширением?", "How do I use the extension?") }) else {
            throw TestFailure(message: "Шапка или ссылка не найдены")
        }
        let labels = content.subviews.compactMap { $0 as? NSTextField }
        let frames = labels.map(\.frame)
        let linkFrame = link.frame
        window.animationBehavior = .none
        controller.show()
        defer { if window.isVisible { window.close() } }
        let controls = content.subviews.flatMap(\.subviews)
        let pickers = controls.compactMap { $0 as? NSSegmentedControl }
        try expect(pickers.count == 1 && pickers.first?.identifier?.rawValue == "LanguageTabs" &&
                   !controls.contains { $0.identifier?.rawValue == "HeaderPicker" ||
                       ["Шапка", "Header"].contains(($0 as? NSTextField)?.stringValue ?? "") },
                   "Должен остаться только выбор языка без подписи и переключателя шапки")
        try expect(HeaderBackground.sparks.map(\.alpha) == [0.22, 0.304, 0.25, 0.38, 0.26],
                   "Только крупная искра должна стать на 5% бледнее")
        let centers: [(CGFloat, CGFloat)] = [(345,72),(385,85),(431,70),(450,40),(367,47)]
        for width: CGFloat in [488, 410, 360, 488] {
            window.setContentSize(NSSize(width: width, height: content.bounds.height))
            content.layoutSubtreeIfNeeded()
            try expect(labels.map(\.frame) == frames && link.frame == linkFrame &&
                       content.hitTest(NSPoint(x: link.frame.midX, y: link.frame.midY)) === link &&
                       header.hitTest(NSPoint(x: width - 32, y: header.frame.midY)) == nil,
                       "Рисунок не должен перекрывать заголовок и ссылку")
            let end = labels.map { $0.frame.minX + $0.intrinsicContentSize.width }.max() ?? 0
            guard let bitmap = header.bitmapImageRepForCachingDisplay(in: header.bounds) else {
                throw TestFailure(message: "Не удалось отрисовать шапку")
            }
            header.cacheDisplay(in: header.bounds, to: bitmap)
            let scale = CGFloat(bitmap.pixelsWide) / width
            let base = bitmap.colorAt(x: 1, y: 1)
            let left = Int(end * scale)
            // No spark can cross the right edge of the text.
            try expect((0..<bitmap.pixelsHigh).allSatisfy { bitmap.colorAt(x: left, y: $0) == base },
                       "Искры должны оставлять зазор после текста")
            if width == 488 && AppLanguage.current == .russian {
                // Measure each centre in a local crop, excluding nearby sparks.
                for (x, y) in centers {
                    let radius = Int((x == 385 ? 23 : x == 431 ? 15 : 10) * scale)
                    func midpoint(_ center: CGFloat, _ ink: (Int) -> Bool) -> CGFloat {
                        let px = Int(center * scale)
                        let pixels = ((px - radius)..<(px + radius)).filter(ink)
                        guard let start = pixels.first, let end = pixels.last else { return -1 }
                        return CGFloat(start + end + 1) / (2 * scale)
                    }
                    let midY = midpoint(y) { bitmap.colorAt(x: Int(x * scale), y: $0) != base }
                    let midX = midpoint(x) { bitmap.colorAt(x: $0, y: Int(y * scale)) != base }
                    try expect(abs(midY - y) <= 0.5 && abs(midX - x) <= 0.5,
                               "Неверное положение искры 04 при x = \(x), y = \(y)")
                }
                guard let form = addressForm(in: content),
                      let lastPixel = (0..<bitmap.pixelsWide).last(where: {
                          bitmap.colorAt(x: $0, y: Int(40 * scale)) != base
                      }) else { throw TestFailure(message: "Не найден край искры 04 или поля") }
                let tip = CGFloat(lastPixel + 1) / scale
                let fields = form.subviews.compactMap { $0 as? NSBox }
                let edges = fields.map { form.convert($0.frame, to: content).maxX }
                print("  Header 04 @", scale, "tip", tip, "field edges", edges)
                try expect(edges.count == 2 && edges.allSatisfy {
                    abs(($0 - tip) - 4.5) <= 0.5 / scale
                }, "Крайняя искра 04 должна быть на 4,5 пункта левее края обоих полей")
            }
        }
    }

    // Measure the rendered glyphs, excluding transparent padding in both controls.
    private static func inkBounds(_ view: NSView) throws -> NSRect {
        guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else {
            throw TestFailure(message: "Не удалось отрисовать элемент")
        }
        view.cacheDisplay(in: view.bounds, to: bitmap)
        let scale = CGFloat(bitmap.pixelsWide) / view.bounds.width
        var ink = NSRect.null
        for y in 0..<bitmap.pixelsHigh {
            for x in 0..<bitmap.pixelsWide where (bitmap.colorAt(x: x, y: y)?.alphaComponent ?? 0) >= 0.5 {
                ink = ink.union(NSRect(x: x, y: bitmap.pixelsHigh - y - 1, width: 1, height: 1))
            }
        }
        guard !ink.isNull else { throw TestFailure(message: "Не виден элемент") }
        return NSRect(x: view.frame.minX + ink.minX / scale, y: view.frame.minY + ink.minY / scale,
                      width: ink.width / scale, height: ink.height / scale)
    }

    private static func luminance(_ color: NSColor) -> CGFloat {
        guard let rgb = color.usingColorSpace(.sRGB) else { return 0 }
        func linear(_ v: CGFloat) -> CGFloat { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear(rgb.redComponent) + 0.7152 * linear(rgb.greenComponent) + 0.0722 * linear(rgb.blueComponent)
    }

    private static func plainGuide(_ value: String) -> String {
        value.replacingOccurrences(of: "\u{00A0}", with: " ")
    }

    private static func checkBreaks(_ text: NSTextView, _ title: NSTextField, _ links: [NSButton]) throws {
        guard let layout = text.layoutManager, let container = text.textContainer,
              let storage = text.textStorage else { throw TestFailure(message: "Нет разметки инструкции") }
        let words = localized("в|на|из|с|к|до|и|или|если|чтобы|to", "in|on|of|to|from|for|with|over|across|and|or|if|&")
        let dangling = #"(?i)(?<![\p{L}@.-])("# + words + #")$"#
        for string in [title.stringValue, text.string] + links.map({ $0.attributedTitle.string }) {
            try expect(string.range(of: #"(?i)(?<![\p{L}@.-])("# + words + #") "#, options: .regularExpression) == nil,
                       "После предлога или союза нужен неразрывный пробел")
        }
        try expect(title.intrinsicContentSize.width <= title.frame.width &&
                   text.string.contains("Send to\u{00A0}Kindle Email") &&
                   text.string.contains(localized("до\u{00A0}25", "and\u{00A0}choose")),
                   "Заголовок и связанные слова должны помещаться без обрезки")
        var issues: [String] = []
        layout.enumerateLineFragments(forGlyphRange: layout.glyphRange(for: container)) { _, used, _, glyphs, _ in
            let range = layout.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
            let row = (storage.string as NSString).substring(with: range).trimmingCharacters(in: .whitespacesAndNewlines)
            if row.range(of: dangling, options: .regularExpression) != nil ||
                used.maxX > text.bounds.maxX + 0.5 || used.maxY > text.bounds.maxY + 0.5 ||
                layout.truncatedGlyphRange(inLineFragmentForGlyphAt: glyphs.location).location != NSNotFound {
                issues.append(row)
            }
        }
        try expect(issues.isEmpty, "Обрыв строки или висячее слово: \(issues)")
        print("  Guide layout", AppLanguage.current.rawValue, text.bounds.size)
    }

    private static func checkGuideAlignment(_ dialog: NSView, _ text: NSTextView, _ close: NSButton) throws {
        guard let title = dialog.subviews.compactMap({ $0 as? NSTextField }).first else {
            throw TestFailure(message: "Нет заголовка инструкции")
        }
        guard let font = title.font else { throw TestFailure(message: "Нет шрифта заголовка") }
        let capCenter = title.frame.maxY - title.firstBaselineOffsetFromTop + font.capHeight / 2
        let circle = try inkBounds(close)
        let right = text.convert(text.bounds, to: dialog).maxX
        guard let document = text.superview, let layout = text.layoutManager, let container = text.textContainer,
              let scroll = text.enclosingScrollView as? GuideScrollView, let storage = text.textStorage else {
            throw TestFailure(message: "Нет маршрута Finder")
        }
        guard let sheet = dialog.window else { throw TestFailure(message: "Нет окна справки") }
        for mode in [NSAppearance.Name.aqua, .darkAqua] {
            var color: NSColor?
            NSAppearance(named: mode)?.performAsCurrentDrawingAppearance {
                color = sheet.backgroundColor.usingColorSpace(.sRGB)
            }
            guard let color else { throw TestFailure(message: "Нет цвета фона справки") }
            let target: CGFloat = mode == .aqua ? 1 : 0.18
            let blue: CGFloat = mode == .aqua ? 1 : 0.195
            try expect(abs(color.redComponent - target) < 0.001 && abs(color.greenComponent - target) < 0.001 &&
                       abs(color.blueComponent - blue) < 0.001 && color.alphaComponent == 1,
                       "Фон справки должен быть белым в светлом режиме и графитовым в тёмном")
        }
        let links = document.subviews.compactMap { $0 as? NSButton }
        let labels = document.subviews.compactMap { $0 as? NSTextField }
        let titles = AppLanguage.current == .russian
            ? ["Адрес Kindle и почта отправителя", "Включение расширения", "Отправка книг на Kindle", "Ограничения"]
            : ["Kindle address and sender email", "Extension setup", "Sending books to Kindle", "Limits"]
        let about = localized("О расширении", "About the extension")
        let contents = [about] + titles
        let introduction = localized("Расширение позволяет отправлять книги на Kindle в пару кликов прямо из Finder. По команде «Отправить на Kindle» в контекстном меню приложение самостоятельно прикрепляет выбранные файлы к письму и отправляет их через «Почту» на твоё устройство.",
                                     "You can send books to your Kindle directly from Finder in just a couple of clicks. When you choose “Send to Kindle” from the shortcut menu, the app automatically attaches the selected files to an email and sends them to your device through Mail.")
        try expect(plainGuide(text.string).hasPrefix(about + "\n" + introduction + "\n"), "Введение должно объяснять выбор команды Finder")
        try checkBreaks(text, title, links)
        let files = localized("\(KindleSelection.maxAttachments) файлов", "\(KindleSelection.maxAttachments) files")
        let total = localized("\(KindleSelection.maxMegabytes) МБ", "\(KindleSelection.maxMegabytes) MB")
        let limitParagraph = localized(
            "Обрати внимание: в одном письме можно отправить до \(files) общим размером до \(total). Если книги не поместятся в одно письмо, приложение распределит их по нескольким письмам. Finder покажет число писем рядом с командой. Файл больше \(total) отправить нельзя.",
            "You can send up to \(files) per email with a combined size of up to \(total). If the books don’t fit in one email, the app splits them across several emails. Finder shows the number of emails next to the command. Individual files over \(total) can’t be sent.")
        try expect(plainGuide(text.string).hasSuffix("\n" + limitParagraph),
                   "Лимиты, разбиение и размер одного файла должны быть одним абзацем")
        try expect(links.map { plainGuide($0.attributedTitle.string) } == contents &&
                   links.allSatisfy { !$0.isBordered && scroll.documentVisibleRect.contains($0.frame) },
                   "В оглавлении должно быть ровно пять ссылок")
        try expect(labels.map { $0.stringValue } == [localized("Настройка", "Setup"), localized("Отправка", "Sending")] &&
                   labels.allSatisfy { $0.textColor == .labelColor && $0.font == .systemFont(ofSize: 13, weight: .semibold) &&
                       !$0.isSelectable && $0.action == nil } &&
                   links[0].frame.maxY <= labels[0].frame.minY && labels[0].frame.maxY <= links[1].frame.minY && labels[1].frame.minY >= links[2].frame.maxY &&
                   labels[1].frame.maxY <= links[3].frame.minY, "Два нейтральных заголовка не должны быть ссылками")
        var neutral = true
        storage.enumerateAttribute(.foregroundColor, in: NSRange(location: 0, length: storage.length)) { color, _, _ in
            if (color as? NSColor) != .labelColor { neutral = false }
        }
        try expect(neutral, "Весь текст инструкции, включая заголовки и номера, должен быть нейтральным")
        guard let headerLink = sheet.sheetParent?.contentView?.subviews.compactMap({ $0 as? NSButton }).first(where: { $0.title == sheet.title }),
              let headerColor = headerLink.attributedTitle.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor
        else { throw TestFailure(message: "Нет ссылки в шапке") }
        for mode in [NSAppearance.Name.aqua, .darkAqua] {
            var minimum: CGFloat = 21
            var themed = true
            NSAppearance(named: mode)?.performAsCurrentDrawingAppearance {
                let background = luminance(sheet.backgroundColor)
                for theme in KindleTheme.allCases {
                    let foreground = luminance(KindleInterface.guideArrowColor(for: theme))
                    minimum = min(minimum, (max(background, foreground) + 0.05) / (min(background, foreground) + 0.05))
                }
                let expected = headerColor.usingColorSpace(.sRGB)
                for link in links {
                    let color = link.attributedTitle.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor
                    if color?.usingColorSpace(.sRGB) != expected { themed = false }
                }
            }
            print("  Arrow contrast \(mode.rawValue) — \(minimum)")
            try expect(themed && minimum >= 3.0, "Цвет ссылок должен совпадать с шапкой, стрелка должна контрастировать с фоном")
        }
        let headerLines = dialog.subviews.compactMap { $0 as? NSBox }
        guard headerLines.count == 1, let headerLine = headerLines.first, headerLine.boxType == .separator else {
            throw TestFailure(message: "Под шапкой должна быть одна закреплённая линия")
        }
        let arrows = dialog.subviews.compactMap { $0 as? NSImageView }
        guard arrows.count == 1, let arrow = arrows.first, arrow.image != nil else {
            throw TestFailure(message: "Нужна одна стрелка вниз")
        }
        guard let topButton = dialog.subviews.compactMap({ $0 as? NSButton }).first(where: {
            $0.accessibilityLabel() == localized("Вернуться к оглавлению", "Back to contents")
        }) else { throw TestFailure(message: "Нет доступной кнопки возврата") }
        try expect(topButton.isHidden && topButton.title.isEmpty && !topButton.isBordered &&
                   topButton.frame.size == NSSize(width: 32, height: 32) && topButton.frame.midX == arrow.frame.midX &&
                   topButton.frame.midY == arrow.frame.midY &&
                   topButton.frame.maxY < scroll.frame.minY && topButton.frame.minY >= 0 &&
                   arrow.frame.minY == 8 && scroll.frame.minY - arrow.frame.maxY == 8,
                   "Квадратная кнопка по центру под текстом должна быть скрыта в начале")
        let chevron = try inkBounds(arrow)
        try expect(chevron.width > 1.4 * chevron.height && chevron.height <= 11,
                   "Внизу нужен лёгкий шеврон без вертикального стержня")
        try expect(!arrow.isHidden && arrow.frame.maxY < scroll.frame.minY && arrow.frame.midX == dialog.bounds.midX,
                   "При открытии стрелка должна быть под текстом по центру")
        let fixedLine = headerLine.frame
        try expect(title.frame.minY - fixedLine.minY == 14 && fixedLine.minY - scroll.frame.maxY == 11,
                   "Отступ до верхней линии должен увеличиться на 8 pt без смещения оглавления относительно линии")
        try expect(fixedLine.minX == dialog.bounds.minX && fixedLine.maxX == dialog.bounds.maxX &&
                   fixedLine.midY < min(title.frame.minY, close.frame.minY) && fixedLine.midY > scroll.frame.maxY,
                   "Верхняя линия должна идти от края до края между шапкой и оглавлением")
        let dividers = document.subviews.compactMap { $0 as? NSBox }.filter { $0.boxType == .separator }
        guard dividers.count == 1, let divider = dividers.first, let last = links.last else {
            throw TestFailure(message: "В прокручиваемом тексте должна быть одна линия после оглавления")
        }
        try expect(divider.frame.minX == text.frame.minX && divider.frame.maxX == text.frame.maxX &&
                   divider.frame.midY - last.frame.maxY == 12.5,
                   "Разделитель должен сохранить положение под оглавлением")
        func ink(at character: Int) -> ClosedRange<CGFloat> {
            let glyph = layout.glyphIndexForCharacter(at: character)
            var line = NSRange()
            let frame = layout.lineFragmentRect(forGlyphAt: glyph, effectiveRange: &line)
            let chars = layout.characterRange(forGlyphRange: line, actualGlyphRange: nil)
            let bounds = CTLineGetBoundsWithOptions(CTLineCreateWithAttributedString(storage.attributedSubstring(from: chars)), .useGlyphPathBounds)
            let baseline = frame.minY + layout.location(forGlyphAt: glyph).y
            return (baseline - bounds.maxY)...(baseline - bounds.minY)
        }
        let boxes = document.subviews.compactMap { $0 as? NSBox }.filter { $0.boxType == .custom }.sorted { $0.frame.minY < $1.frame.minY }
        try expect(boxes.count == 3, "Нужны подсказки для двух адресов и разрешений")
        let examples = document.subviews.compactMap { $0 as? NSImageView }.sorted { $0.frame.minY < $1.frame.minY }
        try expect(examples.count == 3, "Нужны два снимка адресов и снимок расширения")
        let sectionTitles = [localized("Настройка", "Setup"), localized("Отправка", "Sending"), about]
        let guideBody = plainGuide(storage.string)
        var offset = 0
        for line in guideBody.components(separatedBy: "\n") {
            let font: NSFont
            if sectionTitles.contains(line) {
                font = .systemFont(ofSize: 17, weight: .bold)
            } else if titles.contains(line) {
                font = .systemFont(ofSize: 14, weight: .bold)
            } else {
                font = .systemFont(ofSize: 13)
            }
            let range = NSRange(location: offset, length: (line as NSString).length)
            var accents: [String] = []
            let field = localized("Адрес отправителя", "Sender address")
            if line.hasPrefix(introduction) { accents = [AppLanguage.current.finderCommand] }
            if line.contains("Send to Kindle Email") { accents = ["Send to Kindle Email"] }
            if line.contains("Add Address") { accents = ["Add a new e-mail address", "Add Address"] }
            if line.contains(localized("управлять «Почтой»", "control Mail")) {
                accents = [localized("управлять «Почтой»", "control Mail"), localized("доступ к папке", "access to the folder")]
            }
            if line.hasPrefix("1.\t") { accents = [localized("адреса других Kindle", "addresses for other Kindles")] }
            if line.hasPrefix("2.\t") { accents = [field, AddressMenu.addSenderTitle] }
            if line.hasPrefix("3.\t") || line.hasPrefix(localized("Выдели ", "Select one or more")) {
                accents = [AppLanguage.current.finderCommand]
            }
            if line.hasPrefix(localized("Обрати внимание:", "You can send up to")) {
                accents = [localized("25 файлов", "25 files"), localized("18 МБ", "18 MB")]
            }
            let highlights = accents.map { (line as NSString).range(of: $0) }
            try expect(highlights.allSatisfy { $0.location != NSNotFound }, "Не найдено выделение в \(line)")
            for i in 0..<range.length {
                let expectedFont: NSFont = highlights.contains { NSLocationInRange(i, $0) }
                    ? .systemFont(ofSize: 13, weight: .semibold) : font
                let actual = storage.attribute(.font, at: offset + i, effectiveRange: nil) as? NSFont
                if actual == expectedFont { continue }
                try expect((line as NSString).character(at: i) == 0x24D8 && actual?.fontDescriptor.symbolicTraits.contains(.bold) == false,
                           "Проверь выделение в позиции \(i) строки \(line)")
            }
            offset = NSMaxRange(range) + 1
        }
        try expect(links.allSatisfy {
            $0.attributedTitle.attribute(.font, at: 0, effectiveRange: nil) as? NSFont == .systemFont(ofSize: 13)
        }, "Ссылки оглавления должны быть обычного начертания")
        for title in sectionTitles + titles {
            let start = (plainGuide(text.string) as NSString).range(of: title + "\n").location
            guard start != NSNotFound else { throw TestFailure(message: title) }
            let previous: CGFloat
            if title == titles[1] {
                previous = boxes[1].frame.maxY - text.frame.minY
            } else if title == titles[3] {
                previous = boxes[2].frame.maxY - text.frame.minY
            } else if title == sectionTitles[1] {
                previous = examples[2].frame.maxY - text.frame.minY
            } else {
                previous = start == 0 ? divider.frame.maxY - text.frame.minY : ink(at: start - 2).upperBound
            }
            let gap = ink(at: start).lowerBound - previous
            let expected: CGFloat = sectionTitles.contains(title) ? 28 : 20
            print("GAP", dialog.bounds.width, title, gap)
            try expect(abs(gap - expected) <= 0.51, "Отступ перед \(title) равен \(gap) вместо \(expected) pt")
        }
        let command = AppLanguage.current.finderCommand
        let expected = localized(
            "Выдели одну или несколько книг в Finder. Нажми на выделение правой кнопкой мыши и выбери «\(command)».",
            "Select one or more books in Finder. Right-click your selection and choose “\(command)”.")
        try expect(plainGuide(text.string).contains(titles[2] + "\n" + expected) &&
                   plainGuide(text.string).components(separatedBy: expected).count == 2, "Шаги Finder нужны только в разделе отправки")
        let instructions = plainGuide(text.string)
        try expect(!instructions.localizedCaseInsensitiveContains("свободное место") &&
                   !instructions.localizedCaseInsensitiveContains("blank area"), "В инструкции не нужен совет нажать вне поля")
        let hint = localized("Где найти адрес Kindle?", "Where can I find my Kindle address?")
        let first = localized(
            "Чтобы получать книги на Kindle, введи его адрес в соответствующее поле. В это же поле можно добавить адреса других Kindle и при необходимости переключаться между ними.",
            "To receive books on your Kindle, enter its email address in the Kindle address field. You can add addresses for other Kindles in the same field and switch between them as needed.")
        let second = localized(
            "В поле «Адрес отправителя» выбери почту, с которой будут отправляться книги. При нажатии на стрелку адреса из «Почты» подтянутся автоматически. Если нужного адреса ещё нет в «Почте», нажми «\(AddressMenu.addSenderTitle)».",
            "In the Sender address field, choose the email address you’ll send books from. When you click the arrow, your addresses from Mail appear automatically. If the address you want isn’t in Mail yet, click “\(AddressMenu.addSenderTitle)”.")
        let detail = localized(
            "Чтобы найти адрес Kindle, открой «Настройки» → «Ваш аккаунт» → Send to Kindle Email. Там указан адрес, который заканчивается на @kindle.com.",
            "To find your Kindle address, go to Settings → Your Account → Send to Kindle Email. The address shown there ends in @kindle.com.")
        let senderDetail = localized(
            "Если адрес отправителя отличается от адреса регистрации в Amazon, открой на сайте Amazon Manage Your Content and Devices → Preferences → Personal Document Settings. В списке разрешённых адресов нажми Add a new e-mail address, введи адрес отправителя и нажми Add Address.",
            "If the sender’s email address differs from your Amazon account email, go to Manage Your Content and Devices → Preferences → Personal Document Settings on Amazon. In the approved email list, click Add a new e-mail address, enter the sender’s address, then click Add Address.")
        let formatList = "(" + KindleSelection.supportedFormats.joined(separator: ", ") + ")"
        let formatWarning = localized(
            "Выбирай файлы поддерживаемых форматов \(formatList), иначе отправка будет недоступна.",
            "Select only files in supported formats \(formatList), or the Send to Kindle command will be unavailable.")
        try expect(instructions.contains(titles[3] + "\n" + formatWarning + "\n"),
                   "В ограничениях нужны все форматы в скобках и пояснение о блокировке отправки")
        let steps = "1.\t\(first)\n\(detail)\n2.\t\(second)\n\(senderDetail)\n"
        try expect(instructions.contains(titles[0] + "\n" + steps + titles[1] + "\n3.\t") &&
                   !instructions.contains("4.\t") && instructions.components(separatedBy: first).count == 2 &&
                   instructions.components(separatedBy: second).count == 2,
                   "Нужны два шага с подсказками без повторов, включение расширения — шаг 3")
        let permissions = localized(
            "При выборе отправителя или первой отправке разреши приложению управлять «Почтой» и предоставь доступ к папке с книгами.",
            "When you choose a sender or send books for the first time, allow the app to control Mail and grant it access to the folder containing your books.")
        let enable = localized("Чтобы команда «\(command)» появилась в контекстном меню Finder, открой «Системные настройки»",
                               "To add “\(command)” to the Finder shortcut menu, go to System Settings")
        try expect(instructions.contains("3.\t" + enable) &&
                   instructions.contains(expected + "\n" + permissions + "\n" + titles[3]),
                   "Включение должно называть команду Finder, а подсказка о разрешениях — идти после отправки")
        let ranges = [detail, senderDetail, permissions].map { (instructions as NSString).range(of: $0) }
        let box = boxes[0]
        let hintRange = ranges[0]
        let hintGlyphs = layout.glyphRange(forCharacterRange: hintRange, actualCharacterRange: nil)
        for (panel, range) in zip(boxes, ranges) {
            let glyphs = layout.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
            let bounds = layout.boundingRect(forGlyphRange: glyphs, in: container).offsetBy(dx: 0, dy: text.frame.minY)
            try expect(panel.frame.minY == bounds.minY - 10 && panel.frame.maxY == bounds.maxY + 10 &&
                       panel.frame.minX == (panel === boxes[2] ? text.frame.minX : box.frame.minX) &&
                       panel.frame.maxX == text.frame.maxX &&
                       layout.location(forGlyphAt: glyphs.location).x + text.frame.minX - panel.frame.minX == 12 &&
                       panel.frame.maxY < text.frame.minY + ink(at: NSMaxRange(range) + 1).lowerBound &&
                       panel.fillColor.usingColorSpace(.sRGB) == KindleTheme.current.background.usingColorSpace(.sRGB),
                       "Все подсказки должны помещаться на одинаковых плашках без перекрытий")
        }
        let labelsForExamples = [localized("Адрес Kindle", "Kindle address"), localized("Адрес отправителя", "Sender address")]
        let extensionImage = examples[2]
        let end = (instructions as NSString).range(of: sectionTitles[1] + "\n").location - 2
        guard let photo = extensionImage.image, let photoRep = photo.representations.first else {
            throw TestFailure(message: "Нет снимка системных настроек")
        }
        try expect(instructions.contains(localized("«Источники файлов»", "File Providers")) &&
                   photoRep.pixelsWide == 1012 && photoRep.pixelsHigh == 98 &&
                   abs(photo.size.width / photo.size.height - 1012.0 / 98) < 0.001 &&
                   extensionImage.frame.minX == box.frame.minX && extensionImage.frame.maxX == box.frame.maxX &&
                   extensionImage.frame.minY > text.frame.minY + ink(at: end).upperBound &&
                   photo.size.width == extensionImage.frame.width - 20 && photo.size.height <= extensionImage.frame.height - 16 &&
                   extensionImage.hitTest(.zero) == nil, "Снимок расширения должен помещаться под шагом 3 без искажений")
        for (index, imageView) in examples.prefix(2).enumerated() {
            guard let bitmap = imageView.image?.representations.first as? NSBitmapImageRep else {
                throw TestFailure(message: "Нет снимка поля \(index + 1)")
            }
            let previous = ranges[index].location - 2
            let bottom = boxes[index].frame.minY
            try expect(imageView.frame.minX == box.frame.minX && imageView.frame.maxX == box.frame.maxX &&
                       imageView.frame.minY > text.frame.minY + ink(at: previous).upperBound &&
                       imageView.frame.maxY < bottom &&
                       imageView.hitTest(NSPoint(x: imageView.frame.midX, y: imageView.frame.midY)) == nil &&
                       imageView.accessibilityLabel()?.contains(labelsForExamples[index]) == true &&
                       bitmap.pixelsWide == Int((imageView.frame.width - 20) * sheet.backingScaleFactor) &&
                       bitmap.pixelsHigh == Int((imageView.frame.height - 16) * sheet.backingScaleFactor),
                       "Снимки должны быть чёткими и находиться под своими шагами")
            let scale = Int(sheet.backingScaleFactor)
            func hasInk(_ xRange: Range<Int>, _ yRange: Range<Int>) -> Bool {
                xRange.contains { x in yRange.contains { y in
                    guard let c = bitmap.colorAt(x: x * scale, y: y * scale) else { return false }
                    return c.alphaComponent > 0.6 && luminance(c) < 0.65
                } }
            }
            let edge = bitmap.pixelsWide / scale
            try expect(hasInk(2..<100, 1..<21) && hasInk(9..<120, 34..<49) && hasInk((edge-27)..<(edge-9), 35..<49),
                       "На снимке должны быть видны подпись, пример адреса и шеврон")
            let original = imageView.appearance
            defer { imageView.appearance = original }
            for mode in [NSAppearance.Name.aqua, .darkAqua] {
                imageView.appearance = NSAppearance(named: mode)
                guard let frame = imageView.bitmapImageRepForCachingDisplay(in: imageView.bounds) else {
                    throw TestFailure(message: "Не удалось отрисовать рамку")
                }
                imageView.cacheDisplay(in: imageView.bounds, to: frame)
                let w = frame.pixelsWide, h = frame.pixelsHigh
                let softGray: ClosedRange<CGFloat> = mode == .aqua ? 0.79...0.89 : 0.26...0.45
                for (x, y) in [(0, h/2), (w-1, h/2), (w/2, 0), (w/2, h-1)] {
                    guard let c = frame.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else {
                        throw TestFailure(message: "Нет цвета рамки")
                    }
                    let channels = [c.redComponent, c.greenComponent, c.blueComponent]
                    try expect(c.alphaComponent > 0.95 && channels.allSatisfy { softGray.contains($0) && abs($0 - c.redComponent) < 0.01 },
                               "Внешняя рамка снимка \(index + 1) должна быть мягкой серой в \(mode), получено \(c)")
                }
                try expect((frame.colorAt(x: 4 * scale, y: h/2)?.alphaComponent ?? 1) < 0.05,
                           "Между внешней рамкой и полем должен оставаться отступ")
            }
        }
        let firstStep = (plainGuide(text.string) as NSString).range(of: "1.").location
        let style = storage.attribute(.paragraphStyle, at: firstStep, effectiveRange: nil) as? NSParagraphStyle
        let bodyRange = (plainGuide(text.string) as NSString).range(of: first)
        let firstGlyph = layout.glyphIndexForCharacter(at: bodyRange.location)
        let startX = layout.location(forGlyphAt: firstGlyph).x + text.frame.minX
        try expect(box.frame.minX == startX && box.frame.minX == style?.headIndent &&
                   box.frame.maxX == text.frame.maxX && layout.location(forGlyphAt: hintGlyphs.location).x - box.frame.minX == 12,
                   "Левый край плашки должен совпадать с текстом шага, правый — с краем колонки")
        try expect(!instructions.contains(hint), "Подсказке не нужен отдельный заголовок")
        let hintBody = storage.attribute(.paragraphStyle, at: NSMaxRange(hintRange) - 1, effectiveRange: nil) as? NSParagraphStyle
        try expect(style?.lineSpacing == 3 && style?.paragraphSpacing == 92 &&
                   hintBody?.lineSpacing == 3 && hintBody?.paragraphSpacing == 20 &&
                   hintBody?.paragraphSpacingBefore == 10 && hintBody?.tailIndent == -12,
                   "Межстрочный интервал шагов и подсказки — 3 pt, отступы между абзацами сохранены")
        func finishNavigation() throws {
            let deadline = Date().addingTimeInterval(1)
            while scroll.isNavigating && Date() < deadline {
                RunLoop.current.run(until: Date().addingTimeInterval(0.01))
            }
            try expect(!scroll.isNavigating, "Прокрутка должна завершиться")
        }
        scroll.navigate(to: 200, reduceMotion: false)
        RunLoop.current.run(until: Date().addingTimeInterval(0.06))
        let intermediate = scroll.documentVisibleRect.minY
        try expect(intermediate > 0 && intermediate < 200, "Переход должен проходить промежуточные позиции")
        scroll.navigate(to: 350, reduceMotion: false)
        try expect(scroll.documentVisibleRect.minY == intermediate, "Новый переход начинается с текущей позиции")
        try finishNavigation()
        try expect(scroll.documentVisibleRect.minY == 350, "Должна победить последняя цель")
        scroll.navigate(to: 0, reduceMotion: false)
        scroll.navigate(to: 100, reduceMotion: true)
        try expect(!scroll.isNavigating && scroll.documentVisibleRect.minY == 100,
                   "Уменьшение движения отключает анимацию и отменяет предыдущий переход")
        scroll.navigate(to: 0, reduceMotion: true)
        let fixedTitle = title.frame
        let fixedClose = close.frame
        for (index, link) in links.enumerated() {
            try expect(abs(link.frame.midX - link.attributedTitle.size().width / 2 - (index == 0 ? 0 : 16)) <= 0.5 &&
                       (index == 0 || link.frame.minY >= links[index - 1].frame.maxY) &&
                       link.frame.maxX <= document.bounds.maxX && link.image == nil &&
                       link.attributedTitle.size().width <= link.frame.width &&
                       link.font == .systemFont(ofSize: 13),
                       "Оглавление должно помещаться в одну колонку с отступом у подпунктов")
            if index > 0 {
                try expect(links[index - 1].nextKeyView === link, "Порядок Tab должен совпадать с оглавлением")
            }
            let range = (plainGuide(text.string) as NSString).range(of: contents[index] + "\n")
            guard range.location != NSNotFound else { throw TestFailure(message: contents[index]) }
            let glyphs = layout.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
            let rect = layout.boundingRect(forGlyphRange: glyphs, in: container).offsetBy(dx: 0, dy: text.frame.minY)
            link.performClick(nil)
            try finishNavigation()
            let visible = scroll.documentVisibleRect
            try expect(arrow.isHidden == (visible.maxY >= document.bounds.maxY - 0.5) && topButton.isHidden != arrow.isHidden,
                       "После перехода шеврон должен учитывать оставшийся текст")
            if index == contents.count - 1 {
                try expect(arrow.isHidden && !topButton.isHidden, "В конце ограничений нужен возврат к оглавлению")
            }
            try expect(visible.minY > divider.frame.midY && rect.minY >= visible.minY - 1 &&
                       rect.maxY <= visible.maxY && (rect.minY - visible.minY < 8 || visible.maxY >= document.bounds.maxY - 1) &&
                       fixedTitle == title.frame && fixedClose == close.frame && fixedLine == headerLine.frame, "Не виден заголовок \(contents[index]) \(rect) в \(visible)")
            scroll.contentView.scroll(to: .zero)
        }
        let addresses = plainGuide(text.string).components(separatedBy: titles[1] + "\n")[0]
        try expect(addresses.contains(localized("адреса других Kindle", "addresses for other Kindles")) &&
                   addresses.contains(localized("Адрес отправителя", "Sender address")),
                   "Оба адреса и смена Kindle должны быть вместе")
        let item = links[3]
        func highlighted() -> Bool {
            (item.attributedTitle.attribute(.underlineStyle, at: 0, effectiveRange: nil) as? Int ?? 0) != 0
        }
        guard let hover = NSEvent.enterExitEvent(with: .mouseEntered, location: .zero, modifierFlags: [],
                                                timestamp: 0, windowNumber: sheet.windowNumber, context: nil,
                                                eventNumber: 0, trackingNumber: 0, userData: nil),
              let enter = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                          windowNumber: sheet.windowNumber, context: nil, characters: "\r",
                                          charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36) else {
            throw TestFailure(message: "Нет события наведения или Enter")
        }
        func pixels(_ button: NSButton) throws -> Data {
            guard let bitmap = button.bitmapImageRepForCachingDisplay(in: button.bounds) else {
                throw TestFailure(message: "Не удалось отрисовать ссылку")
            }
            button.cacheDisplay(in: button.bounds, to: bitmap)
            return bitmap.tiffRepresentation ?? Data()
        }
        item.mouseExited(with: hover)
        let normal = try pixels(item)
        let normalTitle = item.attributedTitle
        let underlined = NSMutableAttributedString(attributedString: normalTitle)
        underlined.addAttribute(.underlineStyle, value: NSUnderlineStyle.single.rawValue,
                                range: NSRange(location: 0, length: underlined.length))
        let adjacent = try pixels(links[2])
        item.mouseEntered(with: hover)
        let active = try pixels(item)
        let neighbor = try pixels(links[2])
        try expect(highlighted() && item.attributedTitle.isEqual(to: underlined) && active != normal && neighbor == adjacent,
                   "Наведение должно только подчёркивать ссылку под курсором")
        item.mouseExited(with: hover)
        let restored = try pixels(item)
        try expect(!highlighted() && normal == restored, "Подчёркивание должно исчезать после ухода курсора")
        sheet.makeFirstResponder(links[2])
        sheet.selectNextKeyView(nil)
        let focused = try pixels(item)
        try expect(sheet.firstResponder === item && !highlighted() && focused != normal && focused != active,
                   "Фокус после Tab должен отличаться от наведения")
        item.keyDown(with: enter)
        try finishNavigation()
        try expect(scroll.documentVisibleRect.minY > text.frame.minY, "Enter должен переходить к отправке")
        sheet.makeFirstResponder(close)
        scroll.contentView.scroll(to: .zero)
        scroll.contentView.scroll(to: NSPoint(x: 0, y: document.bounds.height - scroll.contentSize.height))
        try expect(arrow.isHidden && !topButton.isHidden, "В конце шеврон уступает место кнопке возврата")
        try expect(scroll.documentVisibleRect.maxY >= document.bounds.maxY - 1 && scroll.documentVisibleRect.minY > 0 &&
                   text.bounds.width <= scroll.contentSize.width, "Последняя строка должна быть доступна без прокрутки по горизонтали")
        let upInk = try inkBounds(topButton)
        try expect(circle.size == NSSize(width: 18, height: 18) && upInk.size == chevron.size &&
                   upInk.midX == chevron.midX && upInk.midY + chevron.midY == 2 * arrow.frame.midY &&
                   dialog.hitTest(NSPoint(x: topButton.frame.midX, y: topButton.frame.midY)) === topButton,
                   "Одинаковые шевроны без постоянного фона, область нажатия принадлежит кнопке")
        guard let up = topButton.subviews.first as? NSImageView,
              let rendered = up.bitmapImageRepForCachingDisplay(in: up.bounds) else {
            throw TestFailure(message: "Не найден шеврон возврата")
        }
        up.cacheDisplay(in: up.bounds, to: rendered)
        var upper = 0, lower = 0
        for y in 0..<rendered.pixelsHigh {
            let mid = rendered.pixelsWide / 2
            for x in (mid - 1)...mid where (rendered.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.2 {
                if y < rendered.pixelsHigh / 2 { upper += 1 } else { lower += 1 }
            }
        }
        try expect(upper > 0 && lower == 0, "Вершина шеврона должна быть направлена вверх")
        let resting = try pixels(topButton)
        topButton.mouseEntered(with: hover)
        let over = try pixels(topButton)
        topButton.highlight(true)
        let pressed = try pixels(topButton)
        topButton.highlight(false)
        topButton.mouseExited(with: hover)
        let normalButton = try pixels(topButton)
        try expect(resting != over && pressed != over && normalButton == resting,
                   "Кнопка возврата должна реагировать на наведение и нажатие")
        topButton.performClick(nil)
        if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            try expect(scroll.isNavigating, "Возврат к оглавлению должен быть плавным")
        }
        try finishNavigation()
        try expect(scroll.documentVisibleRect.minY == 0 && !arrow.isHidden && topButton.isHidden,
                   "При возврате в начало должен снова появиться шеврон")
        let originalSize = document.frame.size
        document.setFrameSize(NSSize(width: originalSize.width, height: scroll.contentSize.height))
        scroll.reflectScrolledClipView(scroll.contentView)
        try expect(arrow.isHidden && topButton.isHidden, "Если всё помещается, оба элемента должны быть скрыты")
        document.setFrameSize(originalSize)
        scroll.reflectScrolledClipView(scroll.contentView)

        print("  \(title.stringValue) — Δy = \(circle.midY - capCenter) pt, Δx = \(circle.maxX - right) pt")
        try expect(abs(circle.midY - capCenter) <= 0.5 &&
                   abs(circle.maxX - right) <= 0.5 && close.frame.size == NSSize(width: 32, height: 32),
                   "Центр кружка должен совпадать с серединой прописной буквы, правый край — с краем текста")
    }


    private static func guideDialog(_ directory: URL) throws {
        defer { AppLanguage.current = .russian }
        try checkGuideWindow(.russian)
        try checkGuideWindow(.english)
    }

    private static func checkGuideWindow(_ language: AppLanguage) throws {
        AppLanguage.current = language
        let controller = KindleSettingsWindow(readers: KindleReaders(devices: []), senderAddress: "", closesMail: false)
        guard let window = controller.window, let content = window.contentView,
              let guide = content.subviews.compactMap({ $0 as? NSButton }).first(where: { $0.title == localized("Как пользоваться расширением?", "How do I use the extension?") }) else {
            throw TestFailure(message: "Не найдена ссылка на инструкцию")
        }
        window.animationBehavior = .none
        window.orderFront(nil)
        defer { window.orderOut(nil) }
        for index in 0...1 {
            window.setContentSize(NSSize(width: index == 0 ? 488 : 360, height: content.bounds.height))
            guide.performClick(nil)
            guard let sheet = window.attachedSheet, let view = sheet.contentView,
                  let scroll = view.subviews.compactMap({ $0 as? NSScrollView }).first,
                  let text = scroll.documentView?.subviews.compactMap({ $0 as? NSTextView }).first,
                  let title = view.subviews.compactMap({ $0 as? NSTextField }).first(where: { plainGuide($0.stringValue) == guide.title }),
                  let close = view.subviews.compactMap({ $0 as? NSButton }).first(where: { $0.accessibilityLabel() == localized("Закрыть", "Close") }) else {
                throw TestFailure(message: "Нет диалога с инструкцией и кнопкой закрытия")
            }
            try expect(view.bounds.width == (index == 0 ? 438 : 360) && sheet.title == guide.title &&
                       scroll.hasVerticalScroller && text.frame.height > scroll.frame.height,
                       "Инструкция должна учитывать ширину родительского окна")
            if language == .russian {
                try expect(
                       plainGuide(text.string).hasPrefix("О расширении\n") && plainGuide(text.string).contains("Отправка книг на Kindle") &&
                       plainGuide(text.string).contains("Ограничения") &&
                       plainGuide(text.string).contains("«Ваш аккаунт» → Send to Kindle Email") &&
                       plainGuide(text.string).contains("В поле «Адрес отправителя» выбери почту") &&
                       plainGuide(text.string).contains("«Добавить адрес отправителя»") && !plainGuide(text.string).contains("«Добавить адрес Kindle»") &&
                       plainGuide(text.string).contains("В списке разрешённых адресов") &&
                       plainGuide(text.string).contains("управлять «Почтой»") &&
                       plainGuide(text.string).contains("Обрати внимание: в одном письме можно отправить до \(KindleSelection.maxAttachments) файлов общим размером до \(KindleSelection.maxMegabytes) МБ.") &&
                       plainGuide(text.string).contains("Файл больше \(KindleSelection.maxMegabytes) МБ") &&
                       !plainGuide(text.string).contains("Проверка отправки") &&
                       !text.isEditable && close.frame.minY > scroll.frame.maxY,
                       "Инструкция должна прокручиваться отдельно от кнопки закрытия")
            }
            try checkGuideAlignment(view, text, close)
            try expect(close.title.isEmpty && close.frame.width >= 32 && close.frame.height >= 32 &&
                       close.frame.minX > title.frame.maxX &&
                       title.intrinsicContentSize.width <= title.frame.width && view.bounds.maxX - close.frame.maxX <= 24 &&
                       view.subviews.compactMap({ $0 as? NSButton }).filter({ !$0.isHidden }).count == 1 &&
                       view.hitTest(NSPoint(x: close.frame.midX, y: close.frame.midY)) === close,
                       "В начале инструкции виден только крестик справа от заголовка")
            sheet.animationBehavior = .none
            if index == 0 {
                guard let escape = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                    windowNumber: sheet.windowNumber, context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}",
                    isARepeat: false, keyCode: 53) else { throw TestFailure(message: "Не создано событие Escape") }
                _ = sheet.performKeyEquivalent(with: escape)
            } else {
                close.performClick(nil)
            }
            let deadline = Date().addingTimeInterval(1)
            while window.attachedSheet != nil && Date() < deadline {
                RunLoop.current.run(until: Date().addingTimeInterval(0.01))
            }
            try expect(window.attachedSheet == nil && window.isVisible && addressForm(in: content)?.isHidden == false,
                       "После закрытия инструкции должна быть видна форма настроек")
        }
    }

    private static func settingsPresentation(_ directory: URL) throws {
        let app = NSApplication.shared
        let controller = KindleSettingsWindow(readers: KindleReaders(devices: []), senderAddress: "", closesMail: true)
        guard let window = controller.window else {
            throw TestFailure(message: "Окно настроек не создано")
        }
        let otherWindow = NSWindow(contentRect: window.frame, styleMask: [.titled], backing: .buffered, defer: false)
        otherWindow.isReleasedWhenClosed = false
        defer {
            window.orderOut(nil)
            otherWindow.close()
        }
        otherWindow.orderFrontRegardless()
        controller.show()
        try expect(window.isVisible && app.orderedWindows.first === window, "Настройки должны открываться на переднем плане")
        otherWindow.orderFrontRegardless()
        controller.bringToFront()
        try expect(app.orderedWindows.first === window && window.level == .normal,
                   "Повторное открытие должно поднимать обычное окно настроек")
    }

    private static func addressForm(in content: NSView) -> NSView? {
        content.subviews.first { $0.identifier?.rawValue == "AddressForm" }
    }

    private static func clickEmptySettingsSpace(in window: NSWindow) throws {
        guard let click = NSEvent.mouseEvent(with: .leftMouseDown, location: NSPoint(x: 10, y: 210),
                                             modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                                             context: nil, eventNumber: 1, clickCount: 1, pressure: 1) else {
            throw TestFailure(message: "Не удалось создать клик в свободном месте окна")
        }
        window.sendEvent(click)
    }

    private static func toggleColors(_ directory: URL) throws {
        let controller = KindleSettingsWindow(readers: KindleReaders(devices: []), senderAddress: "", closesMail: true,
                                              donationImage: NSImage(size: NSSize(width: 150, height: 150)))
        guard let content = controller.window?.contentView,
              let link = content.subviews.flatMap({ $0.subviews }).compactMap({ $0 as? NSButton }).first(where: { $0.accessibilityLabel() == "Boosty" }),
              let linkColor = link.attributedTitle.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor,
              let rgb = linkColor.usingColorSpace(.sRGB),
              let row = content.subviews.first(where: { $0.identifier?.rawValue == "CloseMailRow" }),
              let toggle = row.subviews.compactMap({ $0 as? NSButton }).first,
              let space = CGColorSpace(name: CGColorSpace.sRGB) else {
            throw TestFailure(message: "Не найден переключатель")
        }
        try expect(rgb == NSColor(srgbRed: 0.43, green: 0.54, blue: 0.34, alpha: 1),
                   "Ссылка Boosty должна сохранять исходный оттенок Matcha")
        for (image, center) in [(toggle.image, 11), (toggle.alternateImage, 27)] {
            guard let image, image.size == NSSize(width: 38, height: 22),
                  let context = CGContext(data: nil, width: 38, height: 22, bitsPerComponent: 8,
                                          bytesPerRow: 152, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
                  let data = context.data else { throw TestFailure(message: "Нужен тумблер 38 × 22 pt") }
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
            image.draw(in: NSRect(origin: .zero, size: image.size))
            NSGraphicsContext.restoreGraphicsState()
            let pixels = data.assumingMemoryBound(to: UInt8.self)
            func color(_ x: Int, _ y: Int) -> [Int] {
                (0..<3).map { Int(pixels[y * 152 + x * 4 + $0]) }
            }
            let track = color(38 - center, 11)
            let white = [255, 255, 255]
            try expect((0..<38).filter { color($0, 11).allSatisfy { $0 >= 250 } } == Array(center-9..<center+9) &&
                       (0..<22).filter { color(center, $0).allSatisfy { $0 >= 250 } } == Array(2..<20) &&
                       color(center, 11) == white,
                       "Белый круг 18 pt с отступом 2 pt должен сохранять размер и положение")
            let border = color(19, 0)
            try expect(border != white && border != track && color(19, 21) == border &&
                       color(19, 1) == track && color(19, 20) == track,
                       "Сразу за контуром 1 pt должна начинаться заливка без белого зазора")
            if center == 11 {
                try expect(track.allSatisfy { (205...225).contains($0) }, "Выключенный тумблер должен быть светло-серым")
            }
        }
    }

    private static func settingsAutosave(_ directory: URL) throws {
        _ = NSApplication.shared
        let first = KindleReader(name: "Kindle", address: "test@kindle.com")
        let second = KindleReader(name: "Другой Kindle", address: "other@kindle.com")
        let controller = KindleSettingsWindow(readers: KindleReaders(devices: [first, second], defaultID: first.id),
                                              senderAddress: "test@example.com", closesMail: true)
        guard let window = controller.window, let content = window.contentView,
              let form = addressForm(in: content),
              let closeMailRow = content.subviews.first(where: { $0.identifier?.rawValue == "CloseMailRow" }),
              let toggle = closeMailRow.subviews.compactMap({ $0 as? NSButton }).first(where: {
                  $0.accessibilityLabel() == "Закрывать Почту после отправки"
              }),
              let recipient = form.subviews.compactMap({ $0 as? NSTextField }).first(where: {
                  $0.accessibilityLabel() == "Адрес Kindle"
              }),
              let sender = form.subviews.compactMap({ $0 as? NSTextField }).first(where: {
                  $0.accessibilityLabel() == "Адрес отправителя"
              }) else {
            throw TestFailure(message: "Элементы настроек не найдены")
        }
        try expect(!content.subviews.compactMap { $0 as? NSButton }.contains { $0.title == "Сохранить" },
                   "В окне не должно быть кнопки сохранения")

        var savedReaders: [KindleReaders] = []
        var savedSenders: [String] = []
        var savedToggle: [Bool] = []
        controller.onSaveReaders = { savedReaders.append($0) }
        controller.onSaveSender = { savedSenders.append($0) }
        controller.onSaveCloseMail = { savedToggle.append($0) }
        controller.show()
        defer { window.orderOut(nil) }

        controller.selectKindleAddress(second.address)
        controller.selectSenderFromMail("mail@example.com")
        toggle.performClick(nil)
        try expect(savedReaders.last?.defaultReader == second && savedSenders == ["mail@example.com"] &&
                   savedToggle == [false] && window.isVisible, "Выбор и переключатель должны сохраняться сразу")

        window.makeFirstResponder(recipient)
        guard let kindleEditor = recipient.currentEditor() else {
            throw TestFailure(message: "Не удалось начать ручное редактирование")
        }
        kindleEditor.string = "new@kindle.com"
        controller.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: recipient))
        window.makeFirstResponder(nil)
        try expect(savedReaders.count == 1, "Смена фокуса сама по себе не должна сохранять черновик")
        try clickEmptySettingsSpace(in: window)
        try expect(savedReaders.last?.defaultReader?.address == "new@kindle.com",
                   "Корректный адрес Kindle должен сохраниться по клику в свободном месте")
        try expect(!sender.isEditable && savedSenders == ["mail@example.com"],
                   "Отправитель должен сохраняться только при выборе из списка")

        controller.onSaveReaders = { _ in throw CocoaError(.fileWriteNoPermission) }
        let savedLanguage = AppLanguage.current
        defer { AppLanguage.current = savedLanguage }
        for language in [AppLanguage.russian, .english] {
            AppLanguage.current = language
            let ru = language == .russian
            try expect(SettingsFailure.title == (ru ? "Что-то пошло не так" : "Something went wrong") &&
                       SettingsFailure.details == (ru ? "Попробуй ещё раз." : "Try again."),
                       "Открытие настроек и сохранение языка используют общую ошибку")
            controller.selectKindleAddress(first.address)
            try expect(recipient.stringValue == "new@kindle.com" && controller.matchesSavedReader(savedReaders.last!.defaultReader!),
                       "При отказе записи в поле должен остаться сохранённый получатель")
            let message = ru ? "Что-то пошло не так. Попробуй ещё раз." : "Something went wrong. Try again."
            try expect(window.isVisible && window.attachedSheet == nil && form.subviews.compactMap { $0 as? NSTextField }
                .contains { $0.stringValue == message },
                       "Ошибка записи должна появиться под полем без отдельного окна")
        }
        try expect(!content.subviews.compactMap { $0 as? NSTextField }.contains { $0.stringValue == "Сохранено" },
                   "Успешное автосохранение не требует подтверждения на экране")
    }

    private static func addressAlignment(_ directory: URL) throws {
        let reader = KindleReader(name: "Reader", address: "reader@kindle.com")
        let controller = KindleSettingsWindow(readers: KindleReaders(devices: [reader]),
                                              senderAddress: "sender@example.com", closesMail: false)
        guard let window = controller.window, let content = window.contentView, let form = addressForm(in: content) else {
            throw TestFailure(message: "Нет формы адресов")
        }
        window.animationBehavior = .none
        controller.show()
        defer { window.close() }
        window.makeFirstResponder(nil)
        let fields = form.subviews.compactMap { $0 as? NSTextField }.filter { $0.placeholderString != nil }
        let borders = form.subviews.compactMap { $0 as? NSBox }
        try expect(fields.count == 2, "Ожидаются два поля адресов")
        for field in fields {
            guard let border = borders.first(where: { $0.frame.contains(field.frame) }) else {
                throw TestFailure(message: "Нет рамки поля адреса")
            }
            try expect(field.frame.midY == border.frame.midY && field.frame.height == 19,
                       "Для обоих адресов нужна одна высота строки по центру поля")
            func inkRows() throws -> ClosedRange<Int> {
                let area = border.frame.insetBy(dx: 0, dy: 2)
                guard let bitmap = form.bitmapImageRepForCachingDisplay(in: area) else {
                    throw TestFailure(message: "Не удалось отрисовать адрес")
                }
                form.cacheDisplay(in: area, to: bitmap)
                let scale = CGFloat(bitmap.pixelsWide) / area.width
                let rows = (0..<bitmap.pixelsHigh).filter { y in
                    (Int(10 * scale)..<Int(120 * scale)).contains { x in
                        (bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB)?.redComponent ?? 1) < 0.74
                    }
                }
                guard let top = rows.first, let bottom = rows.last else { throw TestFailure(message: "Текст адреса не виден") }
                try expect(abs(CGFloat(top + bottom + 1 - bitmap.pixelsHigh)) <= scale * 1.5,
                           "Текст должен быть визуально по центру с учётом выносных элементов")
                return top...bottom
            }
            let initial = try inkRows()
            if field.isEditable {
                window.makeFirstResponder(field)
                guard let editor = field.currentEditor() as? NSTextView else { throw TestFailure(message: "Нет редактора Kindle") }
                editor.setSelectedRange(NSRange(location: editor.string.utf16.count, length: 0))
                let editing = try inkRows()
                window.makeFirstResponder(nil)
                let finished = try inkRows()
                try expect(initial == editing && editing == finished, "При редактировании текст не должен сдвигаться")
            }
        }
    }

    private static func settingsLayout(_ directory: URL) throws {
        _ = NSApplication.shared
        let controller = KindleSettingsWindow(readers: KindleReaders(devices: []), senderAddress: "", closesMail: true)
        guard let content = controller.window?.contentView,
              let form = addressForm(in: content) else {
            throw TestFailure(message: "Элементы окна настроек не найдены")
        }
        try expect(!content.subviews.compactMap { $0 as? NSButton }.contains { $0.title == "Проверить настройки" },
                   "У проверки не должно быть отдельной кнопки в общем блоке")
        let closeMailRow = content.subviews.first { $0.identifier?.rawValue == "CloseMailRow" }
        let borders = form.subviews.compactMap { $0 as? NSBox }.sorted { $0.frame.minY < $1.frame.minY }
        try expect(borders.count == 2 && borders[1].frame.minY - borders[0].frame.minY == 68,
                   "Сохраняем компактный интервал между группами адресов")
        try expect(!(form is NSBox) && closeMailRow.map { form.frame.minY + 40 - $0.frame.maxY == 16 } == true,
                   "Без сообщения под адресом переключатель должен стоять ближе к полям")
        let labels = form.subviews.compactMap { $0 as? NSTextField }
        let titles = labels.filter { ["Адрес Kindle", "Адрес отправителя"].contains($0.stringValue) }
        let addresses = labels.filter { $0.placeholderString != nil }
        let toggleLabel = closeMailRow?.subviews.compactMap { $0 as? NSTextField }.first
        try expect(titles.count == 2 && titles.allSatisfy { $0.font?.pointSize == 14 } &&
                   addresses.count == 2 && addresses.allSatisfy { $0.font?.pointSize == 14 && $0.intrinsicContentSize.height <= $0.frame.height } &&
                   toggleLabel?.font?.pointSize == 14,
                   "Подписи и адреса должны быть 14 пт и помещаться в поля")
        let outlines = form.subviews.compactMap { $0 as? NSBox }
        let inactiveBorder = NSColor(srgbRed: 0.82, green: 0.82, blue: 0.84, alpha: 1)
        try expect(outlines.count == 2 && outlines.allSatisfy { outline in
            outline.borderColor.usingColorSpace(.sRGB) == inactiveBorder &&
            titles.contains { $0.frame.minY - outline.frame.maxY == 8 }
        }, "Оба поля должны иметь светло-серую рамку и отступ 8 пт от границы подписи")
        let limits = "До \(KindleSelection.maxMegabytes) МБ и \(KindleSelection.maxAttachments) файлов"
        let headerLabels = content.subviews.compactMap { $0 as? NSTextField }
        try expect(!headerLabels.contains { $0.stringValue == limits }, "Лимиты должны быть в инструкции")
        guard let title = headerLabels.first(where: { $0.stringValue == "Отправка на Kindle" }),
              let guide = content.subviews.compactMap({ $0 as? NSButton }).first(where: { $0.title == "Как пользоваться расширением?" }) else {
            throw TestFailure(message: "Заголовок или ссылка на инструкцию не найдены")
        }
        try expect(title.frame.minX + 3 == form.frame.minX && !content.subviews.contains { $0 is NSImageView } &&
                   !headerLabels.contains { $0.stringValue == "Отправка книг из Finder через Почту" },
                   "Заголовок сохраняет отступ, иконка рисуется только на фоне шапки")
        try expect(guide.attributedTitle.size().width <= guide.frame.width &&
                   title.font == .systemFont(ofSize: 29, weight: .bold) &&
                   headerLabels.count == 1 && guide.frame.minX == form.frame.minX &&
                   title.frame.minY == guide.frame.maxY &&
                   content.subviews.contains { view in
                       view.identifier?.rawValue == "HeaderBackground" &&
                       view.frame.minX == 0 && view.frame.width == content.bounds.width &&
                       view.frame.maxY == content.bounds.maxY && view.frame.minY - form.frame.maxY == 24 &&
                       guide.frame.minY - view.frame.minY == 18 && view.frame.height == 121 &&
                       view.frame.maxY - title.frame.maxY == 44 &&
                       view.hitTest(NSPoint(x: 10, y: view.frame.midY)) == nil
                   },
                   "Шапка должна занимать всю ширину, сохранять отступы и пропускать клики по фону")
        let buttons = form.subviews.compactMap { $0 as? NSButton }
        try expect(buttons.contains { $0.accessibilityLabel() == "Выбрать адрес Kindle" },
                   "В поле Kindle должна быть стрелка выбора адреса")
        let senderHelp = buttons.first { $0.accessibilityLabel() == "Как настроить адрес отправителя" }?.toolTip
        try expect(senderHelp == "Выбери адрес из «Почты» на Mac. Если его нет в списке, нажми «Добавить адрес отправителя». Лучше использовать адрес, на который зарегистрирован твой аккаунт Amazon.",
                   "Подсказка ⓘ должна объяснять, откуда берутся адреса и как подключить новый")
        guard let picker = buttons.first(where: { $0.accessibilityLabel() == "Выбрать адрес из Почты" }),
              let sender = form.subviews.compactMap({ $0 as? NSTextField }).first(where: { $0.accessibilityLabel() == "Адрес отправителя" }) else {
            throw TestFailure(message: "Стрелка или поле отправителя не найдены")
        }
        try expect(picker.frame.minX >= sender.frame.maxX && picker.frame.midY == sender.frame.midY,
                   "Стрелка должна быть справа от текста в строке отправителя")
        try expect(!sender.isEditable && !sender.isSelectable &&
                   !buttons.contains { $0.attributedTitle.string == "Проверить подключение" },
                   "Отправителя можно выбрать из Почты без ручного ввода и отдельной проверки")
    }

    private static func senderConnectionRestoration(_ directory: URL) throws {
        let address = "mail@example.com"
        let saved = AppLanguage.current
        defer { AppLanguage.current = saved }
        for language in AppLanguage.allCases {
            AppLanguage.current = language
            let controller = KindleSettingsWindow(readers: KindleReaders(devices: []),
                                                  senderAddress: address, closesMail: true)
            guard let content = controller.window?.contentView, let form = addressForm(in: content) else {
                throw TestFailure(message: "Поля адресов не найдены")
            }
            let labels = form.subviews.compactMap { $0 as? NSTextField }
            let expected = language == .russian
                ? "Адрес недоступен в Почте. Выбери другой в настройках расширения."
                : "Address unavailable in Mail. Choose another in the extension settings."
            controller.showMissingSender(from: [])
            guard let feedback = labels.first(where: { $0.stringValue == expected }) else {
                throw TestFailure(message: "Ошибка должна появляться и при удалении последнего аккаунта Почты")
            }
            try expect(feedback.intrinsicContentSize.width <= feedback.bounds.width,
                       "Подсказка о недоступном отправителе должна помещаться полностью")
            controller.refreshSenderConnection(from: ["other@example.com"])
            try expect(feedback.stringValue == expected, "Отсутствие выбранного адреса при других доступных адресах")
            controller.refreshSenderConnection(from: [address.uppercased()])
            try expect(feedback.stringValue.isEmpty,
                       "Доступный адрес должен очистить ошибку даже при отличающемся регистре")
        }
    }

    private static func senderConnectionFeedback(_ directory: URL) throws {
        let controller = KindleSettingsWindow(readers: KindleReaders(devices: []),
                                              senderAddress: "old@example.com", closesMail: true)
        guard let content = controller.window?.contentView,
              let form = addressForm(in: content),
              let sender = form.subviews.compactMap({ $0 as? NSTextField }).first(where: { $0.accessibilityLabel() == "Адрес отправителя" }),
              let recipient = form.subviews.compactMap({ $0 as? NSTextField }).first(where: { $0.accessibilityLabel() == "Адрес Kindle" }),
              let outline = form.subviews.compactMap({ $0 as? NSBox }).first(where: { $0.frame.contains(sender.frame) }) else {
            throw TestFailure(message: "Элементы формы не найдены")
        }
        guard let closeMailRow = content.subviews.first(where: { $0.identifier?.rawValue == "CloseMailRow" }) else {
            throw TestFailure(message: "Переключатель закрытия Почты не найден")
        }
        let addressColor = NSColor(srgbRed: 0x62 / 255.0, green: 0x62 / 255.0, blue: 0x62 / 255.0, alpha: 1)
        try expect([recipient, sender].allSatisfy {
            $0.textColor?.usingColorSpace(.sRGB) == addressColor && $0.font == .systemFont(ofSize: 14, weight: .regular)
        }, "Оба адреса должны быть набраны обычным шрифтом 14 пт, цвет sRGB #626262")
        let initialY = closeMailRow.frame.minY
        let labels = form.subviews.compactMap { $0 as? NSTextField }
        controller.refreshSenderConnection(from: ["mail@example.com"])
        recipient.stringValue = "не адрес Kindle"
        controller.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: recipient))
        guard let window = controller.window else { throw TestFailure(message: "Окно настроек не найдено") }
        try clickEmptySettingsSpace(in: window)
        guard let recipientTitle = labels.first(where: { $0.stringValue == "Адрес Kindle" }),
              let senderTitle = labels.first(where: { $0.stringValue == "Адрес отправителя" }),
              let recipientError = labels.first(where: { $0.stringValue == "Введи адрес вида name@kindle.com." }),
              let senderFeedback = labels.first(where: { $0.stringValue == "Адрес недоступен в Почте. Выбери другой в настройках расширения." }) else {
            throw TestFailure(message: "Ошибки обоих адресов должны быть видны")
        }
        try expect(recipientError.frame.minX == recipientTitle.frame.minX &&
                   senderFeedback.frame.minX == senderTitle.frame.minX &&
                   recipient.frame.minY - recipientError.frame.maxY == sender.frame.minY - senderFeedback.frame.maxY &&
                   recipient.frame.minY - sender.frame.minY == 71 &&
                   recipientError.frame.minY >= senderTitle.frame.maxY &&
                   recipientError.textColor == .systemRed && senderFeedback.textColor == .systemRed &&
                   outline.borderColor == .systemRed && sender.stringValue == "old@example.com",
                   "Исчезнувший адрес должен оставаться видимым с красной обводкой и сообщением")
        try expect(initialY - closeMailRow.frame.minY == 8 &&
                   senderFeedback.convert(senderFeedback.bounds, to: content).minY - closeMailRow.frame.maxY == 4,
                   "При двух ошибках должно оставаться место для обеих подписей")
        controller.selectSenderFromMail("mail@example.com")
        try expect(closeMailRow.frame.minY == initialY - 3 && senderFeedback.stringValue.isEmpty &&
                   outline.borderColor != .systemRed && sender.stringValue == "mail@example.com",
                   "Выбор нового адреса должен убрать сообщение и придвинуть переключатель обратно")
    }

    private static func addressMenuStyle(_ directory: URL) throws {
        let saved = (AppLanguage.current, KindleTheme.current)
        defer { (AppLanguage.current, KindleTheme.current) = saved }
        for language in AppLanguage.allCases {
            AppLanguage.current = language
            for theme in KindleTheme.allCases {
                KindleTheme.current = theme
                for kindle in [true, false] {
                    let address = String(repeating: "long.", count: 15) + (kindle ? "@kindle.com" : "@example.org")
                    var selected: String?
                    var added = false
                    let command = kindle ? AddressMenu.addKindleTitle : AddressMenu.addSenderTitle
                    let menu = AddressMenu(addresses: [address, "other@example.org"], currentAddress: address.uppercased(),
                                           addTitle: command, add: { added = true }, remove: kindle ? { _ in } : nil,
                                           select: { selected = $0 })
                    guard let row = menu.items.first?.view, let add = menu.items.last?.view,
                          let pick = row.subviews.compactMap({ $0 as? NSButton }).first,
                          let action = add.subviews.compactMap({ $0 as? NSButton }).first,
                          let mark = row.subviews.compactMap({ $0 as? NSImageView }).first,
                          let plus = add.subviews.compactMap({ $0 as? NSImageView }).first else {
                        throw TestFailure(message: "Нужны адрес, галочка и команда с плюсом")
                    }
                    row.frame.size.width = menu.minimumWidth
                    add.frame.size.width = menu.minimumWidth
                    let buttons = row.subviews.compactMap { $0 as? NSButton }
                    try expect(menu.items.first?.state == .on && mark.image != nil && plus.image != nil &&
                               plus.frame.midX == mark.frame.midX && plus.frame.maxX < action.frame.minX &&
                               pick.frame.minX == action.frame.minX && action.title == command &&
                               pick.accessibilityLabel() == address && action.accessibilityLabel() == command &&
                               pick.toolTip == address && pick.cell?.lineBreakMode == .byTruncatingMiddle &&
                               buttons.count == (kindle ? 2 : 1), "Проверка строк меню, \(language), \(theme)")
                    if kindle {
                        let cross = buttons[1]
                        try expect(cross.frame.midX == menu.minimumWidth - 18.5 && cross.frame.minX > pick.frame.maxX &&
                                   cross.contentTintColor == .secondaryLabelColor && cross.frame.width >= 24,
                                   "Крестик должен совпасть с шевроном и иметь удобную область нажатия")
                    }
                    menu.menu(menu, willHighlight: menu.items[1])
                    if theme == .matcha {
                        guard let enter = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                                                          timestamp: 0, windowNumber: 0, context: nil,
                                                          characters: "\r", charactersIgnoringModifiers: "\r",
                                                          isARepeat: false, keyCode: 36) else {
                            throw TestFailure(message: "Нет события Enter")
                        }
                        try expect(menu.performKeyEquivalent(with: enter) && selected == "other@example.org",
                                   "Enter выбирает выделенный адрес")
                        menu.menu(menu, willHighlight: menu.items.last)
                        try expect(menu.performKeyEquivalent(with: enter) && added, "Enter вызывает добавление")
                        added = false
                        menu.menu(menu, willHighlight: nil)
                        try expect(!menu.performKeyEquivalent(with: enter), "Без выделения Enter не выполняет действие")
                    }
                    menu.performActionForItem(at: 0)
                    try expect(selected == address && !added, "Выбор должен передавать полный адрес")
                    if theme == .matcha {
                        action.performClick(nil)
                        try expect(added, "Кнопка добавления должна вызывать исходную команду")
                    }
                }
            }
        }
    }

    private static func kindleAddressRemoval(_ directory: URL) throws {
        let first = KindleReader(name: "Первая", address: "first@kindle.com")
        let second = KindleReader(name: "Вторая", address: "second@kindle.com")
        var readers = KindleReaders(devices: [first, second], defaultID: first.id)
        var selected: String?
        var requestedRemoval: String?
        let menu = AddressMenu(addresses: readers.devices.map(\.address), currentAddress: first.address,
                               add: {}, remove: { requestedRemoval = $0 }, select: { selected = $0 })
        guard let row = menu.items[1].view,
              let cross = row.subviews.compactMap({ $0 as? NSButton }).first(where: {
                  $0.accessibilityLabel() == "Удалить \(second.address)"
              }),
              let pick = row.subviews.compactMap({ $0 as? NSButton }).first(where: { $0.title == second.address }) else {
            throw TestFailure(message: "В строке адреса ожидаются выбор и крестик удаления")
        }
        try expect(cross.frame.minX > pick.frame.maxX && menu.items.last?.title == "Добавить адрес Kindle",
                   "Крестик должен быть справа, а добавление оставаться внизу")
        cross.performClick(nil)
        try expect(requestedRemoval == second.address && selected == nil && readers.defaultReader == first,
                   "Крестик должен запросить удаление своего адреса без его выбора")
        let confirmation = KindleSettingsWindow.kindleRemovalAlert(for: requestedRemoval ?? "")
        try expect(confirmation.messageText == "Удалить адрес Kindle?" &&
                   confirmation.informativeText == "\(second.address) будет удалён из списка читалок." &&
                   confirmation.buttons.map(\.title) == ["Отмена", "Удалить"],
                   "Подтверждение должно показывать нужный адрес и предлагать отмену")
        pick.performClick(nil)
        try expect(selected == second.address, "Нажатие на адрес выбирает его обычным способом")
        readers.removeAddress(first.address)
        try expect(readers.devices == [second] && readers.defaultReader == second,
                   "После удаления основного адреса должен остаться следующий адрес")
        let controller = KindleSettingsWindow(readers: readers, senderAddress: "test@example.com", closesMail: true)
        var saved: KindleReaders?
        controller.onSaveReaders = { saved = $0 }
        controller.removeKindleAddress(second.address)
        try expect(saved?.devices.isEmpty == true && saved?.defaultReader == nil,
                   "Удаление последнего адреса должно сохраняться сразу после подтверждения")
    }

    private static func readerList(_ directory: URL) throws {
        _ = NSApplication.shared
        let first = KindleReader(name: "Первая", address: "first@kindle.com")
        let second = KindleReader(name: "Вторая", address: "second@kindle.com")
        var readers = KindleReaders(devices: [first, second], defaultID: first.id)
        let menu = AddressMenu(addresses: readers.devices.map(\.address), currentAddress: first.address,
                               add: {}) { readers.selectAddress($0) }
        let rows = menu.items.filter { !$0.isSeparatorItem }
        try expect(rows.map(\.title) == [first.address, second.address, "Добавить адрес Kindle"], "Адреса и «Добавить адрес Kindle» должны быть в одном меню")
        try expect(rows.first?.state == .on && rows[1].state == .off, "Текущий адрес должен быть отмечен")
        menu.performActionForItem(at: 1)
        try expect(readers.defaultReader == second && readers.devices == [first, second],
                   "Выбор существующего адреса должен сохранить оба адреса и записи читалок")
        readers.selectAddress(second.address.uppercased())
        try expect(readers.devices.count == 2 && readers.defaultID == second.id, "Регистр не должен создавать дубликаты")
        readers.selectAddress("new@kindle.com")
        try expect(readers.devices.count == 3 && readers.defaultReader?.address == "new@kindle.com",
                   "Новый адрес должен добавляться и становиться текущим")
        try expect(readers.devices.prefix(2) == [first, second], "Добавление не должно заменять старые адреса")
    }

    private static func readerListLayout(_ directory: URL) throws {
        _ = NSApplication.shared
        let addresses = (1...12).map { "family-reader-\($0)@kindle.com" }
        var adding = false
        let menu = AddressMenu(addresses: addresses, currentAddress: addresses[0],
                               add: { adding = true }, select: { _ in })
        try expect(menu.items.prefix(addresses.count).map(\.title) == addresses, "Длинный список должен содержать все адреса")
        try expect(menu.items.dropLast().last?.isSeparatorItem == true && menu.items.last?.title == "Добавить адрес Kindle",
                   "Добавление должно стоять внизу меню после разделителя")
        menu.performActionForItem(at: menu.numberOfItems - 1)
        try expect(adding, "Кнопка должна начинать добавление нового адреса")
        let empty = AddressMenu(addresses: [], currentAddress: "", add: {}, select: { _ in })
        try expect(empty.items.map(\.title) == ["Добавить адрес Kindle"] &&
                   empty.items.first?.accessibilityLabel() == "Добавить адрес Kindle", "В пустом списке нужен один пункт без разделителя")
    }

    private static func senderLoadingState(_ directory: URL) throws {
        let controller = KindleSettingsWindow(readers: KindleReaders(devices: []),
                                              senderAddress: "", closesMail: true)
        controller.loadAccounts = { [] }
        guard let content = controller.window?.contentView,
              let form = addressForm(in: content),
              let picker = form.subviews.compactMap({ $0 as? NSButton }).first(where: { $0.accessibilityLabel() == "Выбрать адрес из Почты" }),
              let indicator = form.subviews.compactMap({ $0 as? NSProgressIndicator }).first,
              let label = form.subviews.compactMap({ $0 as? NSTextField }).first(where: { $0.stringValue == "Загружаем адреса…" }),
              let sender = form.subviews.compactMap({ $0 as? NSTextField }).first(where: { $0.accessibilityLabel() == "Адрес отправителя" }) else {
            throw TestFailure(message: "Элементы загрузки адресов не найдены")
        }
        try expect(label.isHidden && indicator.isHidden && !sender.isHidden, "Индикатор должен появляться только при запросе")
        picker.performClick(nil)
        try expect(!label.isHidden && !indicator.isHidden && sender.isHidden && picker.isHidden,
                   "Загрузка должна отображаться прямо в поле отправителя")
        let deadline = Date().addingTimeInterval(2)
        while picker.isHidden && Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.01))
        }
        try expect(label.isHidden && indicator.isHidden && !picker.isHidden && picker.isEnabled &&
                   !sender.isHidden && sender.stringValue.isEmpty,
                   "Пустой ответ должен вернуть поле и стрелку без выбора отправителя")
        let feedback = form.subviews.compactMap { $0 as? NSTextField }.first { $0.frame.maxY < sender.frame.minY }
        try expect(feedback?.stringValue.isEmpty == true, "Пустой список не должен дублировать пункт добавления под полем")
    }

    private static func senderList(_ directory: URL) throws {
        _ = NSApplication.shared
        let addresses = (1...9).map { "user\($0)@example.com" }
        let controller = KindleSettingsWindow(readers: KindleReaders(devices: []),
                                              senderAddress: addresses[0].uppercased(), closesMail: true)
        var selected: String?
        var openedURLs: [URL] = []
        guard let window = controller.window,
              let form = window.contentView.flatMap({ addressForm(in: $0) }) else {
            throw TestFailure(message: "Окно настроек не создано")
        }
        let labels = form.subviews.compactMap { $0 as? NSTextField }
        guard let sender = labels.first(where: { $0.accessibilityLabel() == "Адрес отправителя" }) else {
            throw TestFailure(message: "Поле отправителя не найдено")
        }
        controller.show()
        defer { window.orderOut(nil) }
        window.makeFirstResponder(sender)
        try expect(sender.currentEditor() == nil, "Список отправителей не должен открывать текстовый редактор")
        var fieldWasFocusedAtOpen = true
        controller.onSaveSender = { selected = $0 }
        controller.openExternalURL = { url in
            openedURLs.append(url)
            fieldWasFocusedAtOpen = sender.currentEditor() != nil
            return openedURLs.count == 1
        }
        let menu = controller.senderAddressMenu(accounts: addresses)
        let addTitle = "Добавить адрес отправителя"
        try expect(menu.items.prefix(addresses.count).map(\.title) == addresses, "Все адреса отправителя должны быть доступны в меню")
        try expect(menu.items.first?.state == .on, "Текущий адрес определяется без учёта регистра")
        try expect(menu.items.dropLast().last?.isSeparatorItem == true && menu.items.last?.title == addTitle &&
                   menu.items.last?.accessibilityLabel() == addTitle,
                   "Подключение аккаунта должно быть доступно внизу списка")
        menu.performActionForItem(at: menu.numberOfItems - 1)
        try expect(openedURLs.map(\.absoluteString) == ["x-apple.systempreferences:com.apple.Internet-Accounts-Settings.extension?ADD_ACCOUNT"] && selected == nil,
                   "Добавление должно открывать системный раздел учётных записей и сохранять текущий выбор")
        try expect(!fieldWasFocusedAtOpen && sender.currentEditor() == nil,
                   "Поле должно потерять фокус до открытия системных настроек")
        let feedback = labels.first { $0.frame.maxY < sender.frame.minY }
        try expect(feedback?.stringValue.isEmpty == true,
                   "Успешное открытие системного раздела не должно показывать временную подсказку")
        menu.performActionForItem(at: addresses.count - 1)
        try expect(selected == addresses.last, "Нажатие должно выбирать адрес из списка")
        let empty = controller.senderAddressMenu(accounts: [])
        try expect(empty.items.map(\.title) == [addTitle], "Подключение аккаунта доступно и в пустом списке")
        empty.performActionForItem(at: 0)
        try expect(openedURLs.count == 2, "Пункт в пустом списке тоже должен открывать настройки macOS")
        try expect(labels.contains { $0.stringValue == "Открой «Почта → Добавить учётную запись»." },
                   "Если системный раздел не открылся, под полем должен появиться путь через Почту")
    }

    private static func senderRefreshAfterSettings(_ directory: URL) throws {
        let saved = AppLanguage.current
        defer { AppLanguage.current = saved }
        for language in AppLanguage.allCases {
            AppLanguage.current = language
            try checkSenderRefreshAfterSettings()
        }
    }

    private static func checkSenderRefreshAfterSettings() throws {
        let previous = "old@example.com"
        let added = "new@example.com"
        let controller = KindleSettingsWindow(readers: KindleReaders(devices: []),
                                              senderAddress: previous, closesMail: true)
        guard let window = controller.window else { throw TestFailure(message: "Окно не найдено") }
        var fetches = 0
        var accounts = [previous, added]
        var opensSettings = true
        var selected: String?
        controller.loadAccounts = {
            fetches += 1
            return accounts
        }
        controller.openExternalURL = { _ in opensSettings }
        controller.onSaveSender = { selected = $0 }
        let didReturn = Notification(name: NSWindow.didBecomeKeyNotification, object: window)
        controller.windowDidBecomeKey(didReturn)
        try expect(controller.takeRefreshedSenderMenu() == nil && fetches == 0,
                   "Обычное переключение на окно не должно обращаться к Почте")

        let menu = controller.senderAddressMenu(accounts: [previous])
        menu.performActionForItem(at: menu.numberOfItems - 1)
        controller.windowDidBecomeKey(didReturn)
        let deadline = Date().addingTimeInterval(2)
        while fetches < 1 && Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.01))
        }
        // Opening the menu refreshes feedback again, so inspect it before taking the menu.
        guard let form = window.contentView.flatMap({ addressForm(in: $0) }) else {
            throw TestFailure(message: "Нет формы адресов после возврата")
        }
        let fields = form.subviews.compactMap { $0 as? NSTextField }
        guard let sender = fields.first(where: { $0.stringValue == previous }),
              let feedback = fields.first(where: { $0.frame.maxY < sender.frame.minY }) else {
            throw TestFailure(message: "Нет поля отправителя или подписи под ним")
        }
        try expect(feedback.stringValue.isEmpty && selected == nil,
                   "После добавления аккаунта не должно быть подсказки или автоматического выбора")
        guard let refreshed = controller.takeRefreshedSenderMenu() else {
            throw TestFailure(message: "После возврата новое меню должно быть готово")
        }
        try expect(refreshed.items.prefix(2).map(\.title) == [previous, added] &&
                   refreshed.items.first?.state == .on && selected == nil,
                   "Обновление должно добавить новый адрес и сохранить прежний выбор")
        refreshed.performActionForItem(at: 1)
        try expect(selected == added && controller.takeRefreshedSenderMenu() == nil,
                   "Новый адрес должен выбираться из готового списка, который используется один раз")
        controller.windowDidBecomeKey(didReturn)
        RunLoop.current.run(until: Date().addingTimeInterval(0.02))
        try expect(fetches == 1, "Следующее переключение на окно не должно запускать повторную загрузку")

        accounts = [previous]
        menu.performActionForItem(at: menu.numberOfItems - 1)
        controller.windowDidBecomeKey(didReturn)
        let secondDeadline = Date().addingTimeInterval(2)
        while fetches < 2 && Date() < secondDeadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.01))
        }
        let unavailable = AppLanguage.current == .russian
            ? "Адрес недоступен в Почте. Выбери другой в настройках расширения."
            : "Address unavailable in Mail. Choose another in the extension settings."
        try expect(feedback.stringValue == unavailable && feedback.textColor == .systemRed,
                   "После возврата должна сохраняться ошибка недоступного отправителя")
        try expect(fetches == 2 && controller.takeRefreshedSenderMenu() == nil,
                   "Если новый аккаунт ещё не появился, стрелка должна запросить список заново")
        opensSettings = false
        menu.performActionForItem(at: menu.numberOfItems - 1)
        controller.windowDidBecomeKey(didReturn)
        RunLoop.current.run(until: Date().addingTimeInterval(0.02))
        try expect(fetches == 2, "После неудачного перехода автоматическая загрузка не нужна")
    }

    private static func kindleAddressEntry(_ directory: URL) throws {
        let reader = KindleReader(name: "Kindle", address: "old@kindle.com")
        let controller = KindleSettingsWindow(readers: KindleReaders(devices: [reader], defaultID: reader.id),
                                              senderAddress: "sender@example.com", closesMail: true)
        guard let window = controller.window,
              let form = window.contentView.flatMap({ addressForm(in: $0) }) else {
            throw TestFailure(message: "Окно не найдено")
        }
        let labels = form.subviews.compactMap { $0 as? NSTextField }
        let buttons = form.subviews.compactMap { $0 as? NSButton }
        guard let field = labels.first(where: { $0.accessibilityLabel() == "Адрес Kindle" }),
              let outline = form.subviews.compactMap({ $0 as? NSBox }).first(where: {
                  $0.frame.contains(field.frame)
              }),
              let picker = buttons.first(where: { $0.accessibilityLabel() == "Выбрать адрес Kindle" }) else {
            throw TestFailure(message: "Поле адреса Kindle не найдено")
        }
        controller.show()
        defer { window.orderOut(nil) }
        var saved: KindleReaders?
        controller.onSaveReaders = { saved = $0 }
        let menu = controller.kindleAddressMenu()
        menu.performActionForItem(at: menu.numberOfItems - 1)
        guard let editor = field.currentEditor() as? NSTextView else {
            throw TestFailure(message: "Добавить должно ставить курсор в адрес Kindle")
        }
        let hint = "Нажми на свободное место, чтобы сохранить."
        try expect(editor.string.isEmpty && editor.selectedRange().length == 0 &&
                   !picker.isHidden && !buttons.contains { $0.title == "Сохранить" } &&
                   !labels.contains { $0.stringValue == hint },
                   "При добавлении пустого адреса подсказка о сохранении должна быть скрыта")
        let didChange = Notification(name: NSControl.textDidChangeNotification, object: field)
        editor.string = "reader@kindle.com.example"
        controller.controlTextDidChange(didChange)
        try expect(!labels.contains { $0.stringValue == hint }, "Для неверного адреса подсказка должна быть скрыта")
        try clickEmptySettingsSpace(in: window)
        try expect(field.currentEditor() == nil && outline.borderColor == .systemRed && saved == nil &&
                   labels.contains { $0.stringValue == "Введи адрес вида name@kindle.com." },
                   "Клик вне поля с ошибочным адресом должен подсветить ошибку")

        window.makeFirstResponder(field)
        guard let corrected = field.currentEditor() as? NSTextView else {
            throw TestFailure(message: "Не удалось исправить адрес")
        }
        corrected.string = "\u{FEFF} test.reader_123@KINDLE.COM \u{200B}"
        controller.controlTextDidChange(didChange)
        try expect(labels.contains { $0.stringValue == hint }, "Подсказка должна появиться после исправления адреса")
        let enter = #selector(NSResponder.insertNewline(_:))
        try expect(controller.control(field, textView: corrected, doCommandBy: enter) &&
                   saved == nil && field.currentEditor() != nil,
                   "Enter не должен сохранять даже корректный черновик")
        try clickEmptySettingsSpace(in: window)
        try expect(saved?.defaultReader?.address == "test.reader_123@KINDLE.COM" &&
                   saved?.devices.contains(reader) == true && field.currentEditor() == nil &&
                   outline.borderColor != .systemRed && !labels.contains { $0.stringValue == hint },
                   "Клик по свободному месту должен сохранить корректный адрес и убрать подсказку")

        try expect(KindleReader.accepts("reader+test@free.kindle.com") &&
                   !KindleReader.accepts("@kindle.com") && !KindleReader.accepts("a..b@kindle.com") &&
                   !KindleReader.accepts("reader@kindle") && !KindleReader.accepts("reader@fakekindle.com"),
                   "Маска должна проверять всю строку и оба поддерживаемых домена")
    }

    private static func donationFooterLayout(_ directory: URL) throws {
        let controller = KindleSettingsWindow(readers: KindleReaders(devices: []), senderAddress: "", closesMail: true)
        guard let content = controller.window?.contentView,
              let footer = content.subviews.first(where: { view in
                  view.subviews.compactMap { $0 as? NSTextField }.contains { $0.stringValue == "Поддержите автора приложения" }
              }),
              let divider = footer.subviews.compactMap({ $0 as? NSBox }).first(where: { $0.boxType == .separator }),
              let qrSpace = footer.subviews.first(where: { view in
                  view.subviews.compactMap { $0 as? NSTextField }.contains { $0.stringValue == "QR-код" }
              }) else {
            throw TestFailure(message: "Блок поддержки, разделитель или место под QR-код отсутствует")
        }
        let labels = footer.subviews.compactMap { $0 as? NSTextField }
        guard let title = labels.first(where: { $0.stringValue == "Поддержите автора приложения" }),
              let message = labels.first(where: {
                  $0.stringValue.replacingOccurrences(of: "\n", with: " ") == "Если отправлять книги стало проще, буду рада твоей поддержке на"
              }) else {
            throw TestFailure(message: "Подписи блока поддержки не найдены")
        }
        try expect(labels.count == 2 && !footer.subviews.contains { $0 is NSImageView } &&
                   title.font == .systemFont(ofSize: 16, weight: .semibold),
                   "В блоке поддержки нужны только заголовок и пояснение без сердечка")
        try expect(title.frame.maxY - qrSpace.frame.maxY == 3.5 && message.frame.maxY < title.frame.minY,
                   "Заголовок выровнен по верху QR-кода, а новая фраза находится ниже")
        try expect(title.intrinsicContentSize.width <= title.frame.width &&
                   title.intrinsicContentSize.height <= title.frame.height && title.frame.maxX < qrSpace.frame.minX,
                   "Заголовок поддержки должен целиком помещаться в одну строку слева от QR-кода")
        let line = footer.convert(divider.frame, to: content)
        let palette = content.subviews.first { $0.identifier?.rawValue == "AppearanceRows" }
        try expect(palette.map { $0.frame.minY + 4 - line.maxY == 28 } == true,
                   "От переключателя языка до линии над блоком поддержки должно быть 28 пунктов")
        try expect(!(footer is NSBox) &&
                   line.height == 1 && line.minX > 0 && line.minX == content.bounds.maxX - line.maxX &&
                   line.minY > footer.convert(qrSpace.frame, to: content).maxY &&
                   qrSpace.frame.width == qrSpace.frame.height,
                   "Блок без рамки должен быть под тонким разделителем с симметричными отступами")
        for width: CGFloat in [488, 410, 360, 488] {
            controller.window?.setContentSize(NSSize(width: width, height: content.bounds.height))
            content.layoutSubtreeIfNeeded()
            try expect(footer.frame.width == width - 56 && title.frame.minY > message.frame.maxY &&
                       message.frame.minY > 0 && footer.frame.height <= 131,
                       "На каждой ширине обе подписи должны помещаться в компактный блок")
            for label in [title, message] {
                let size = label.cell?.cellSize(forBounds: NSRect(x: 0, y: 0, width: label.frame.width, height: 1000))
                try expect(label.frame.maxX < qrSpace.frame.minX && (size?.height ?? 1000) <= label.frame.height,
                           "Текст поддержки должен переноситься целиком слева от QR-кода")
            }
        }
    }

    private static func themeAccentColors(_ directory: URL) throws {
        defer { KindleTheme.current = .matcha }
        guard let space = CGColorSpace(name: CGColorSpace.sRGB) else {
            throw TestFailure(message: "Нет цветового пространства sRGB")
        }
        let paletteRGB: [KindleTheme: Int] = [
            .black: 0xFFFFFF, .graphite: 0xE4E6EB, .ube: 0x534078, .fig: 0xF7DBE6,
            .raspberry: 0xFFE2ED, .matcha: 0x425C36, .jade: 0xD7FFF4, .seaglass: 0x245C52, .alpine: 0x305878
        ]
        for theme in KindleTheme.allCases {
            KindleTheme.current = theme
            let controller = KindleSettingsWindow(readers: KindleReaders(devices: []), senderAddress: "", closesMail: true)
            guard let root = controller.window?.contentView,
                  let toggleRow = root.subviews.first(where: { $0.identifier?.rawValue == "CloseMailRow" }),
                  let knob = toggleRow.subviews.compactMap({ $0 as? NSButton }).first?.alternateImage,
                  let picker = root.subviews.flatMap({ $0.subviews }).compactMap({ $0 as? NSSegmentedControl }).first,
                  let link = root.subviews.flatMap({ $0.subviews }).compactMap({ $0 as? DonationButton }).first,
                  let context = CGContext(data: nil, width: 144, height: 24, bitsPerComponent: 8, bytesPerRow: 576,
                                          space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
                  let data = context.data else { throw TestFailure(message: "Нет переключателя языка или Почты") }
            guard let window = controller.window,
                  let guide = root.subviews.compactMap({ $0 as? NSButton }).first(where: {
                      $0.title == localized("Как пользоваться расширением?", "How do I use the extension?")
                  }) else { throw TestFailure(message: "Нет ссылки на инструкцию") }
            window.animationBehavior = .none
            window.orderFront(nil)
            defer { window.orderOut(nil) }
            guide.performClick(nil)
            guard let sheet = window.attachedSheet, let dialog = sheet.contentView,
                  let scroll = dialog.subviews.compactMap({ $0 as? NSScrollView }).first,
                  let document = scroll.documentView,
                  let hint = document.subviews.compactMap({ $0 as? NSBox }).first(where: { $0.boxType == .custom }),
                  let arrow = dialog.subviews.compactMap({ $0 as? NSImageView }).first else {
                throw TestFailure(message: "Не найдены плашка и стрелка инструкции")
            }
            let links = document.subviews.compactMap { $0 as? NSButton }
            let arrowColor = KindleInterface.guideArrowColor(for: theme).usingColorSpace(.sRGB)
            let headerColor = guide.attributedTitle.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor
            try expect(hint.fillColor.usingColorSpace(.sRGB) == theme.background.usingColorSpace(.sRGB) &&
                       arrow.contentTintColor?.usingColorSpace(.sRGB) == arrowColor && links.count == 5 &&
                       links.allSatisfy {
                           let color = $0.attributedTitle.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor
                           return color?.usingColorSpace(.sRGB) == headerColor?.usingColorSpace(.sRGB)
                       }, "Плашка, стрелка и ссылки инструкции должны учитывать тему \(theme.rawValue)")
            guard let top = dialog.subviews.compactMap({ $0 as? NSButton }).first(where: {
                $0.accessibilityLabel() == localized("Вернуться к оглавлению", "Back to contents")
            }), let close = dialog.subviews.compactMap({ $0 as? NSButton }).first(where: {
                $0.accessibilityLabel() == localized("Закрыть", "Close")
            }) else { throw TestFailure(message: "Нет кнопок инструкции") }
            scroll.contentView.scroll(to: NSPoint(x: 0, y: document.bounds.height - scroll.contentSize.height))
            let base = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast ? theme.strong : theme.accent
            let expected = [base.redComponent, base.greenComponent, base.blueComponent].map { Int(($0 * 255).rounded()) }
            guard let glyph = top.subviews.first as? NSImageView else { throw TestFailure(message: "Нет значка возврата") }
            try expect(glyph.image === arrow.image && glyph.contentTintColor?.usingColorSpace(.sRGB) == arrowColor &&
                       glyph.frame.size == arrow.frame.size, "Одинаковый размер, символ и цвет шевронов во всех темах")
            do {
                context.clear(CGRect(x: 0, y: 0, width: 144, height: 24))
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
                context.saveGState()
                context.translateBy(x: -20, y: -20)
                context.scaleBy(x: 2, y: 2)
                close.draw(close.bounds)
                context.restoreGState()
                NSGraphicsContext.restoreGraphicsState()
                let bytes = data.assumingMemoryBound(to: UInt8.self)
                func matches(_ x: Int, _ y: Int, _ rgb: [Int]) -> Bool {
                    let offset = y * context.bytesPerRow + x * 4
                    return (0..<3).allSatisfy { abs(Int(bytes[offset + $0]) - rgb[$0]) <= 2 }
                }
                let white = (4..<20).contains { y in (3..<21).contains { x in matches(x, y, [255, 255, 255]) } }
                try expect(white && matches(12, 2, expected),
                           "Белый крестик на цветном фоне в теме \(theme.rawValue)")
            }
            window.endSheet(sheet)
            let swatch = KindleSettingsWindow.themeSwatch(theme, selected: true)
            guard let hex = paletteRGB[theme] else { throw TestFailure(message: "Нет цвета темы") }
            let expectedMark = [hex >> 16, (hex >> 8) & 255, hex & 255]
            func containsMark(_ data: UnsafeMutablePointer<UInt8>, stride: Int) -> Bool {
                for y in 7..<20 {
                    for x in 6..<21 {
                        let offset = y * stride + x * 4
                        if (0..<3).allSatisfy({ abs(Int(data[offset + $0]) - expectedMark[$0]) <= 2 }) { return true }
                    }
                }
                return false
            }
            let pixels = data.assumingMemoryBound(to: UInt8.self)
            func rgb(_ x: Int) -> [Int] { (0..<3).map { Int(pixels[12 * context.bytesPerRow + x * 4 + $0]) } }
            for segment in 0...1 {
                picker.selectedSegment = segment
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
                context.clear(CGRect(x: 0, y: 0, width: 144, height: 24))
                swatch.draw(in: NSRect(x: 0, y: 0, width: 28, height: 28))
                let background = rgb(7)
                let swatchOutline = rgb(1)
                let swatchFits = containsMark(pixels, stride: context.bytesPerRow) && rgb(4) == background && rgb(23) == background && rgb(26) == swatchOutline &&
                    pixels[12 * context.bytesPerRow + 3] == 0 &&
                    pixels[12 * context.bytesPerRow + 2 * 4 + 3] == 0 &&
                    pixels[12 * context.bytesPerRow + 3 * 4 + 3] == 0 &&
                    pixels[12 * context.bytesPerRow + 24 * 4 + 3] == 0
                let foreground = theme.languageForeground
                let channels = [foreground.redComponent, foreground.greenComponent, foreground.blueComponent]
                    .map { Int(($0 * 255).rounded()) }
                knob.draw(in: NSRect(x: 100, y: 1, width: 38, height: 22))
                picker.draw(picker.bounds)
                NSGraphicsContext.restoreGraphicsState()
                let active = segment == 0 ? 4 : 84
                let white = [255, 255, 255]
                let left = segment == 0 ? background : white
                let right = segment == 1 ? background : white
                try expect(rgb(0) == rgb(44) && rgb(44) == rgb(87) && rgb(44) != left && rgb(44) != right &&
                           rgb(43) == left && rgb(45) == right && rgb(1) == left && rgb(86) == right,
                           "Разделитель и контур должны совпадать по цвету и толщине без тёмного шва")
                // Read the glyphs inside the selected half, away from its white outer corners.
                let start = segment * 44
                var textPixels = 0
                for y in 5..<19 {
                    for x in (start + 5)..<(start + 39) {
                        let offset = y * context.bytesPerRow + x * 4
                        if (0..<3).allSatisfy({ abs(Int(pixels[offset + $0]) - channels[$0]) <= 35 }) {
                            textPixels += 1
                        }
                    }
                }
                let fill = NSColor(srgbRed: CGFloat(background[0]) / 255, green: CGFloat(background[1]) / 255,
                                   blue: CGFloat(background[2]) / 255, alpha: 1)
                let base = luminance(fill)
                func ratio(_ color: NSColor) -> CGFloat {
                    let ink = luminance(color)
                    return (max(base, ink) + 0.05) / (min(base, ink) + 0.05)
                }
                print("  Contrast", theme.rawValue, ratio(foreground), ratio(theme.checkmarkColor), textPixels)
                try expect(textPixels > 3 && ratio(foreground) >= 4.5 && ratio(theme.checkmarkColor) >= 3,
                           "Недостаточный контраст текста или знака в теме \(theme.rawValue)")
                try expect(swatchFits && picker.bounds.size == NSSize(width: 88, height: 24),
                           "Образец 20 pt с зазором и область нажатия языка 88 × 24 pt")
                guard let retina = CGContext(data: nil, width: 176, height: 48, bitsPerComponent: 8,
                                             bytesPerRow: 704, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
                      let retinaData = retina.data else { throw TestFailure(message: "Нет контекста Retina") }
                retina.scaleBy(x: 2, y: 2)
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current = NSGraphicsContext(cgContext: retina, flipped: false)
                picker.draw(picker.bounds)
                NSGraphicsContext.restoreGraphicsState()
                let rgba = retinaData.assumingMemoryBound(to: UInt8.self)
                let visibleRows = (0..<48).filter { rgba[$0 * retina.bytesPerRow + 88 * 4 + 3] > 0 }
                let visibleColumns = (0..<176).filter { rgba[24 * retina.bytesPerRow + $0 * 4 + 3] > 0 }
                try expect(visibleRows == Array(1..<47) && visibleColumns == Array(0..<176),
                           "На Retina переключатель должен занимать 176 × 46 пикселей с отступом по пикселю сверху и снизу")
                let top = context.bytesPerRow + 119 * 4
                let outline = (0..<3).map { Int(pixels[top + $0]) }
                let inside = (0..<3).map { Int(pixels[top + context.bytesPerRow + $0]) }
                try expect(outline == rgb(44) && outline == swatchOutline && inside == background,
                           "Контуры выбранного цвета, тумблера и языка должны совпадать во всех темах")
                try expect(rgb(active) == background && rgb(110) == background && rgb(127) == white && rgb(88 - active) == [255, 255, 255] &&
                           (link.attributedTitle.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor)?.usingColorSpace(.sRGB) == theme.accent,
                           "Фон сегмента и тумблера должен совпадать с образцом темы, а ссылка — с акцентом в теме \(theme.rawValue)")
            }
        }
    }

    private static func inlineDonationLink(_ directory: URL) throws {
        defer { AppLanguage.current = .russian }
        for language in AppLanguage.allCases {
            AppLanguage.current = language
            let controller = KindleSettingsWindow(readers: KindleReaders(devices: []), senderAddress: "", closesMail: false,
                                                  donationImage: NSImage(size: NSSize(width: 150, height: 150)))
            guard let window = controller.window, let root = window.contentView,
                  let link = root.subviews.flatMap({ $0.subviews }).compactMap({ $0 as? DonationButton })
                    .first(where: { $0.accessibilityLabel() == "Boosty" }),
                  let footer = link.superview,
                  let qr = footer.subviews.compactMap({ $0 as? DonationButton }).first(where: { $0 !== link }),
                  let message = footer.subviews.compactMap({ $0 as? NSTextField }).first(where: {
                      $0.stringValue.contains("проще") || $0.stringValue.contains("easier")
                  }) else { throw TestFailure(message: "Не найден текст поддержки") }
            guard let header = root.subviews.first(where: { $0.identifier?.rawValue == "HeaderBackground" }),
                  let heading = root.subviews.compactMap({ $0 as? NSTextField }).first,
                  let guide = root.subviews.compactMap({ $0 as? NSButton }).first(where: { $0.title.hasSuffix("?") }) else {
                throw TestFailure(message: "Отсутствует шапка")
            }
            let inset: CGFloat = language == .english ? 2 : 0
            try expect(header.frame.height == 121 - inset && header.frame.maxY - heading.frame.maxY == 44 &&
                       guide.frame.minY - header.frame.minY == 18 + inset &&
                       guide.frame.maxY - heading.frame.minY == 2 * inset,
                       "Интервал заголовок-ссылка должен сохраняться при увеличении полей шапки")
            let expected = language == .russian
                ? "Если отправлять книги стало проще, буду рада твоей поддержке на Boosty ↗"
                : "If sending books is easier now, I’d love your support on Boosty ↗"
            for width: CGFloat in [488, 410, 360, 488] {
                window.setContentSize(NSSize(width: width, height: root.frame.height))
                root.layoutSubtreeIfNeeded()
                if width == 488 {
                    try expect(abs(qr.frame.minY - 30) <= 1 && abs(footer.bounds.maxY - qr.frame.maxY - 30) <= 1,
                               "У блока поддержки должно быть около 30 пунктов над QR и под ним")
                }
                let phrase = (message.stringValue + " " + link.attributedTitle.string)
                    .split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
                try expect(phrase == expected && link.attributedTitle.string == "Boosty ↗" &&
                           link.attributedTitle.size().width <= link.frame.width && link.frame.maxX < qr.frame.minX &&
                           abs(link.frame.minY - message.frame.minY) <= 2 && footer.bounds.contains(link.frame),
                           "Ссылка и стрелка должны завершать фразу на одной строке")
                let title = footer.subviews.compactMap { $0 as? NSTextField }.first { $0 !== message }
                try expect(title?.font == .systemFont(ofSize: 16, weight: .semibold) &&
                           qr.frame.maxX == footer.bounds.maxX &&
                           footer.convert(qr.frame, to: root).maxX == addressForm(in: root)?.frame.maxX,
                           "Заголовок поддержки 16 пт semibold, правый край матрицы совпадает с краем полей")
                try expect(qr.frame.width == qr.frame.height && footer.bounds.contains(qr.frame) &&
                           abs(qr.frame.minY - link.frame.minY - 2.5) <= 0.5 &&
                           (3...4.5).contains((title?.frame.maxY ?? 0) - qr.frame.maxY) &&
                           qr.frame.minX - link.frame.maxX >= qr.frame.width * 4 / 33,
                           "Матрица QR должна быть выровнена по тексту и сохранять белое поле")
                for x in [link.frame.minX + 5, link.frame.maxX - 5] {
                    let point = footer.convert(NSPoint(x: x, y: link.frame.midY), to: root)
                    try expect(footer.hitTest(point) === link, "Слово и стрелка должны реагировать как одна ссылка")
                }
            }
        }
    }

    private static func donationQRRendering(_ directory: URL) throws {
        let url = URL(fileURLWithPath: "Assets/DonationQR.png")
        let expected = "https://boosty.to/its_too_much/donate?qr=true"
        func check(_ image: CGImage, _ name: String) throws {
            let request = VNDetectBarcodesRequest()
            request.symbologies = [.qr]
            try VNImageRequestHandler(cgImage: image).perform([request])
            try expect(request.results?.compactMap(\.payloadStringValue) == [expected],
                       "QR должен читаться и вести на страницу поддержки: \(name)")
            print("  QR", name, image.width, image.height)
        }
        guard let image = NSImage(contentsOf: url),
              let original = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            throw TestFailure(message: "Нет исходного QR-кода")
        }
        try check(original, "PNG")
        let controller = KindleSettingsWindow(readers: KindleReaders(devices: []), senderAddress: "",
                                              closesMail: false, donationImage: image)
        guard let window = controller.window, let root = window.contentView,
              let qr = root.subviews.flatMap(\.subviews).compactMap({ $0 as? DonationButton })
                .first(where: { $0.image === image }) else {
            throw TestFailure(message: "Нет кнопки с QR-кодом")
        }
        window.animationBehavior = .none
        window.orderFront(nil)
        defer { window.orderOut(nil) }
        for mode in [NSAppearance.Name.aqua, .darkAqua] {
            window.appearance = NSAppearance(named: mode)
            window.displayIfNeeded()
            root.layoutSubtreeIfNeeded()
            let rect = qr.convert(qr.bounds, to: root).insetBy(dx: -8, dy: -8)
            guard let bitmap = root.bitmapImageRepForCachingDisplay(in: rect) else {
                throw TestFailure(message: "Не удалось получить изображение QR в окне")
            }
            window.effectiveAppearance.performAsCurrentDrawingAppearance {
                root.cacheDisplay(in: rect, to: bitmap)
            }
            guard let rendered = bitmap.cgImage else { throw TestFailure(message: "Нет изображения QR") }
            try check(rendered, "\(mode) \(qr.bounds.width) pt")
        }
    }

    private static func donationLinks(_ directory: URL) throws {
        let image = NSImage(size: NSSize(width: 150, height: 150))
        let controller = KindleSettingsWindow(readers: KindleReaders(devices: []), senderAddress: "", closesMail: true,
                                              donationImage: image)
        guard let content = controller.window?.contentView,
              let guide = content.subviews.compactMap({ $0 as? NSButton }).first(where: { $0.title == "Как пользоваться расширением?" }),
              let qr = content.subviews.flatMap({ $0.subviews }).compactMap({ $0 as? NSButton }).first(where: {
                  $0.accessibilityLabel() == "QR-код для поддержки автора"
              }),
              let link = qr.nextKeyView as? NSButton, link.accessibilityLabel() == "Boosty", link.nextKeyView === guide else {
            throw TestFailure(message: "Оба элемента для перехода на Boosty должны быть доступны в порядке Tab")
        }
        try expect(link.frame.maxX < qr.frame.minX && qr.image === image && link.accessibilityRole() == .link,
                   "Ссылка должна находиться в тексте слева от QR-кода")
        try expect(link.attributedTitle.string == "Boosty ↗" && link.image == nil,
                   "Стрелка должна входить в ту же ссылку без точки")
        final class CursorProbe: DonationButton {
            var regions: [(NSRect, NSCursor)] = []
            override func addCursorRect(_ rect: NSRect, cursor: NSCursor) {
                regions.append((rect, cursor))
            }
        }
        for button in [qr, link] {
            try expect(button is DonationButton, "QR-код и ссылка должны показывать курсор-руку")
            let probe = CursorProbe(frame: button.frame)
            probe.resetCursorRects()
            try expect(probe.regions.count == 1 && probe.regions.first?.0 == button.bounds &&
                       probe.regions.first?.1 == NSCursor.pointingHand,
                       "Курсор-рука должен действовать на всей кнопке и только в её границах")
        }
        for button in [guide, link] {
            let attributes = button.attributedTitle.attributes(at: 0, effectiveRange: nil)
            try expect(attributes[.font] as? NSFont == .systemFont(ofSize: button === guide ? 12 : 14) &&
                       attributes[.underlineStyle] as? Int == NSUnderlineStyle.single.rawValue &&
                       (attributes[.foregroundColor] as? NSColor)?.usingColorSpace(.sRGB) == link.contentTintColor?.usingColorSpace(.sRGB),
                       "Обе ссылки должны быть подчёркнуты, цвет и размер должны соответствовать теме и тексту")
        }
        var openedURLs: [URL] = []
        controller.openExternalURL = { url in
            openedURLs.append(url)
            return true
        }
        qr.performClick(nil)
        link.performClick(nil)
        let expected = "https://boosty.to/its_too_much/donate?qr=true"
        try expect(openedURLs.map(\.absoluteString) == [expected, expected], "QR и ссылка должны открывать страницу из QR-кода")
    }

    private static func sendHistory(_ directory: URL) throws {
        let first = directory.appendingPathComponent("first.epub")
        let second = directory.appendingPathComponent("second.epub")
        let reader = "reader@kindle.com"
        var history = KindleSendHistory()
        history.add([first], to: reader, status: .handedOff, subject: "first")
        history.add([second], to: reader, status: .handedOff, subject: "second")
        history.add([first, second], to: reader, status: .notSent)
        try expect(!history.record([.sent], for: ["first", "second"]), "Неполный ответ не должен менять историю")
        try expect(history.record([.sent, .outbox], for: ["first", "second"]), "Статусы писем должны сохраниться")
        history.add([second], to: reader, status: .handedOff, subject: "waiting")
        try expect(history.record([.pending, .pending], for: ["first", "second"]),
                   "Отсутствие результата не должно стирать подтверждённые статусы")
        try expect(history.finishChecking(["waiting", "second"]), "Письмо без подтверждения должно получить понятный статус")
        let data = try JSONEncoder().encode(history)
        let restored = try JSONDecoder().decode(KindleSendHistory.self, from: data)
        try expect(restored.entries.map(\.status) == [.unconfirmed, .notSent, .unconfirmed, .sent] &&
                   restored.entries[1].filenames == ["first.epub", "second.epub"] &&
                   restored.entries.last?.recipient == reader,
                   "История должна хранить имена файлов и состояние каждого письма")
        for _ in 0..<101 { history.add([first], to: reader, status: .notSent) }
        try expect(history.entries.count == 100, "История должна хранить 100 свежих записей")
    }

    private static func systemAppearance(_ directory: URL) throws {
        var darkSpark: NSColor?
        defer { KindleTheme.current = .matcha }
        for theme in KindleTheme.allCases {
            KindleTheme.current = theme
            let settings = KindleSettingsWindow(readers: KindleReaders(devices: []), senderAddress: "", closesMail: false)
            guard let window = settings.window, let root = window.contentView,
                  let header = root.subviews.first(where: { $0.identifier?.rawValue == "HeaderBackground" }),
                  let field = addressForm(in: root)?.subviews.compactMap({ $0 as? NSTextField }).first(where: { $0.isEditable }),
                  let picker = root.subviews.flatMap(\.subviews).compactMap({ $0 as? NSSegmentedControl }).first else {
                throw TestFailure(message: "Нет окна или полей настроек")
            }
            let icons = root.subviews.flatMap(\.subviews).compactMap { $0 as? NSButton }.filter {
                $0.action == NSSelectorFromString("showHelp:")
            }
            try expect(icons.count == 3 && icons.allSatisfy { $0.contentTintColor == .systemGray },
                       "Все три значка подсказок должны быть системными серыми")
            for mode in [NSAppearance.Name.aqua, .darkAqua, .aqua] {
                window.appearance = NSAppearance(named: mode)
                window.displayIfNeeded()
                var valid = false
                window.effectiveAppearance.performAsCurrentDrawingAppearance {
                    guard let body = window.backgroundColor.usingColorSpace(.sRGB),
                          let text = field.textColor?.usingColorSpace(.sRGB),
                          let bitmap = header.bitmapImageRepForCachingDisplay(in: header.bounds) else { return }
                    header.cacheDisplay(in: header.bounds, to: bitmap)
                    guard let top = bitmap.colorAt(x: 4, y: 4)?.usingColorSpace(.sRGB) else { return }
                    if mode == .darkAqua {
                        // Sample the centre of the largest spark in design 04.
                        let spark = (0..<bitmap.pixelsWide).compactMap {
                            bitmap.colorAt(x: $0, y: bitmap.pixelsHigh * 85 / 121)?.usingColorSpace(.sRGB)
                        }.max { $0.redComponent < $1.redComponent }
                        guard let spark else { return }
                        if darkSpark == nil { darkSpark = spark }
                        let channels = [spark.redComponent, spark.greenComponent, spark.blueComponent]
                        valid = spark == darkSpark && (channels.max()! - channels.min()!) < 0.02 &&
                            (0.17...0.25).contains(spark.redComponent - top.redComponent) &&
                            body.redComponent < 0.2 && text.redComponent > 0.8 &&
                            top.redComponent > body.redComponent && top.redComponent < 0.25 &&
                            abs(top.redComponent - top.greenComponent) < 0.01
                    } else {
                        valid = body.redComponent > 0.98 && text.redComponent < 0.5 && top.redComponent > 0.85
                    }
                }
                try expect(valid, "Окно должно менять оформление без перезапуска, \(theme.rawValue) \(mode)")
            }
            if theme == .matcha {
                for selected in 0...1 {
                    picker.selectedSegment = selected
                    try expect((picker as? LanguagePicker)?.titleFont(forSegment: selected) == .systemFont(ofSize: 12, weight: .medium) &&
                               (picker as? LanguagePicker)?.titleFont(forSegment: 1 - selected) == .systemFont(ofSize: 12, weight: .regular),
                               "Только выбранный язык должен иметь среднее начертание")
                    guard let bitmap = picker.bitmapImageRepForCachingDisplay(in: picker.bounds) else {
                        throw TestFailure(message: "Не удалось отрисовать языки")
                    }
                    picker.cacheDisplay(in: picker.bounds, to: bitmap)
                    let scale = bitmap.pixelsWide / 88
                    let divider = Int((43.5 * Double(scale)).rounded())
                    for (index, range) in [(0, scale..<divider), (1, (divider + scale)..<(87 * scale))] {
                        let letters = range.filter { x in
                            (5 * scale..<19 * scale).contains { y in
                                (bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB)?.redComponent ?? 1) < 0.45
                            }
                        }
                        guard let first = letters.first, let last = letters.last else {
                            throw TestFailure(message: "Не видна надпись языка")
                        }
                        let left = first - range.lowerBound
                        let right = range.upperBound - last - 1
                        print("  \(picker.label(forSegment: index) ?? "") selected=\(index == selected) @\(scale)x: \(left)/\(right) px")
                        try expect(picker.bounds.size == NSSize(width: 88, height: 24) && min(left, right) >= 8 * scale,
                                   "Буквы RU и ENG должны помещаться с запасом в сегментах по 44 пункта")
                        try expect(abs(left - right) <= 1, "Отступы видимых букв должны отличаться максимум на пиксель")
                    }
                }
            }
        }
    }


    private static func systemHelpBackground(_ directory: URL) throws {
        defer { KindleTheme.current = .matcha }
        for theme in KindleTheme.allCases {
            KindleTheme.current = theme
            let settings = KindleSettingsWindow(readers: KindleReaders(devices: []), senderAddress: "", closesMail: false)
            guard let view = settings.helpContent("Подсказка", width: 294)?.view,
                  let text = view.subviews.first as? NSTextView else { throw TestFailure(message: "Нет подсказки") }
            try expect((view.layer?.backgroundColor?.alpha ?? 0) == 0 && (view.layer?.borderWidth ?? 0) == 0 &&
                       !text.drawsBackground && text.string == "Подсказка" && view.bounds.contains(text.frame),
                       "Подсказка должна пропускать системный фон без цветной рамки")
        }
    }

    private static func groupedHistory(_ directory: URL) throws {
        defer { AppLanguage.current = .russian; KindleTheme.current = .matcha }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 3 * 3600)!
        let midnight = calendar.date(from: DateComponents(year: 2026, month: 12, day: 14))!
        let longName = String(repeating: "Длинное имя ", count: 15) + ".epub"
        let longAddress = String(repeating: "reader", count: 9) + "@kindle.com"
        func entry(_ offset: Double) -> KindleSendHistory.Entry {
            .init(date: midnight.addingTimeInterval(offset), filenames: [longName, "second.pdf"],
                  recipient: longAddress, subject: nil, status: .unconfirmed)
        }
        let input = [entry(-1), entry(0), entry(60)]
        let rows = KindleSendHistory.rows(for: input, calendar: calendar)
        guard rows.count == 8, case let .day(today) = rows[0], case let .delivery(newest, _) = rows[1],
              case let .delivery(second, _) = rows[3], case let .day(yesterday) = rows[5] else {
            throw TestFailure(message: "Одна дата над каждой группой отправок")
        }
        try expect(today == midnight && newest.date == input[2].date && second.date == midnight &&
                   yesterday == calendar.startOfDay(for: input[0].date), "Нужны местные сутки с новыми записями вверху")
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        try expect(KindleSendHistory.rows(for: input, calendar: calendar).count == 7,
                   "После смены часового пояса границы групп должны измениться")
    }

    private static func historyFileLimit(_ directory: URL) throws {
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        let reader = "reader@kindle.com"
        func urls(_ names: [String]) -> [URL] { names.map { directory.appendingPathComponent($0) } }
        let newest = ["a.epub", "a.epub", "b.pdf", "c.pdf", "d.epub"]
        for count in [98, 100] {
            var history = KindleSendHistory()
            let old = (0..<count).map { "old\($0).epub" }
            history.add(urls(Array(old[90...])), to: reader, status: .handedOff, subject: "old", date: date)
            for start in [75, 50, 25, 0] {
                history.add(urls(Array(old[start..<min(start + 25, 90)])), to: reader, status: .sent,
                            date: date.addingTimeInterval(Double(100 - start)))
            }
            history.add(urls(newest), to: reader, status: .notSent, date: date.addingTimeInterval(200))
            let restored = try JSONDecoder().decode(KindleSendHistory.self, from: JSONEncoder().encode(history))
            guard let last = restored.entries.last else { throw TestFailure(message: "Пустая история") }
            try expect(restored.entries.flatMap(\.filenames) == newest + Array(old.prefix(95)) &&
                       restored.entries.first?.status == .notSent && last.filenames == Array(old[90..<95]) &&
                       last.date == date && last.recipient == reader && last.subject == "old" && last.status == .unconfirmed,
                       "\(count) + 5 должны оставить 5 новых файлов и 95 прежних с данными письма")
            try expect(history.record([.sent], for: ["old"]) && history.entries.last?.status == .sent,
                       "Статус частичного письма должен обновляться")
        }

        let legacy: [KindleSendHistory.Entry] = [
            .init(date: date, filenames: ["hidden"], recipient: reader, subject: nil, status: .sent),
            .init(date: date.addingTimeInterval(86400), filenames: ["100", "101"], recipient: reader, subject: nil, status: .sent),
            .init(date: date.addingTimeInterval(172800), filenames: Array(repeating: "same", count: 99),
                  recipient: reader, subject: nil, status: .notSent),
            .init(date: date.addingTimeInterval(259200), filenames: [], recipient: reader, subject: nil, status: .sent)
        ]
        let data = try JSONEncoder().encode(["entries": legacy])
        var archive = try JSONDecoder().decode(KindleSendHistory.self, from: data)
        let rows = KindleSendHistory.rows(for: archive.entries)
        let names = rows.compactMap { row -> String? in
            if case let .delivery(_, name) = row { return name }
            return nil
        }
        try expect(rows.count == 102 && names == Array(repeating: "same", count: 99) + ["100"] &&
                   archive.entries.flatMap(\.filenames).count == 102, "Просмотр не меняет архив и не оставляет пустых дат")
        archive.add(urls(newest), to: reader, status: .sent)
        try expect(archive.entries.flatMap(\.filenames) == newest + Array(repeating: "same", count: 95),
                   "При новой отправке старый архив должен сократиться до 100 последних файлов")
    }

    private static func historyFileOrder(_ directory: URL) throws {
        let files = ["a.epub", "b.pdf", "a.epub"] + (4...25).map { "book\($0).epub" }
        var history = KindleSendHistory()
        history.add(files.map { directory.appendingPathComponent($0) }, to: "reader@kindle.com",
                    status: .handedOff, subject: "batch")
        let data = try JSONEncoder().encode(history)
        var restored = try JSONDecoder().decode(KindleSendHistory.self, from: data)
        try expect(restored.record([.sent], for: ["batch"]), "Нужно обновить статус письма")
        let rows = KindleSendHistory.rows(for: restored.entries)
        let names = rows.compactMap { row -> String? in
            guard case let .delivery(entry, name) = row, entry.status == .sent,
                  entry.date == history.entries[0].date, entry.recipient == "reader@kindle.com" else { return nil }
            return name
        }
        try expect(names == files && rows.count == 26 && restored.entries.count == 1 &&
                   restored.entries[0].filenames == files, "Файлы сохраняют порядок и повторы, в архиве остаётся одно письмо")
    }

    private static func settingsOnly(_ directory: URL) throws {
        let original = AppLanguage.current
        defer { AppLanguage.current = original }
        for language in AppLanguage.allCases {
            AppLanguage.current = language
            let settings = KindleSettingsWindow(readers: KindleReaders(devices: []),
                                                senderAddress: "sender@example.com", closesMail: true)
            guard let window = settings.window, let root = window.contentView,
                  let header = root.subviews.first(where: { $0.identifier?.rawValue == "HeaderBackground" }),
                  let form = addressForm(in: root),
                  let address = form.subviews.compactMap({ $0 as? NSTextField }).first(where: { $0.isEditable }),
                  let guide = root.subviews.compactMap({ $0 as? NSButton }).first(where: { $0.title.hasSuffix("?") }) else {
                throw TestFailure(message: "Нужны шапка, инструкция и адреса")
            }
            root.layoutSubtreeIfNeeded()
            func tree(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(tree) }
            let views = tree(root)
            let titles = ["Настройки", "История отправок", "Settings", "Send history", "Тема", "Theme"]
            try expect(!views.contains { $0 is NSTableView || $0 is NSStackView ||
                       $0.identifier?.rawValue == "ActiveTabUnderline" || $0.identifier?.rawValue == "ThemePicker" ||
                       ($0 as? NSButton)?.action == NSSelectorFromString("changeTheme:") ||
                       titles.contains(($0 as? NSButton)?.title ?? "") ||
                       titles.contains(($0 as? NSTextField)?.stringValue ?? "") },
                       "Не должно быть вкладок, заголовка настроек и скрытой таблицы истории")
            try expect(guide.nextKeyView === address && !form.isHidden && !address.isHiddenOrHasHiddenAncestor &&
                       header.frame.maxY == root.bounds.maxY && header.frame.minY - form.frame.maxY == 24 &&
                       root.bounds.contains(form.frame) && form.frame.minX == 28,
                       "Форма должна идти сразу под шапкой, Tab из инструкции ведёт к адресу")
            try expect(views.contains { $0.identifier?.rawValue == "LanguageTabs" } &&
                       views.contains { $0.identifier?.rawValue == "AppearanceRows" } &&
                       views.contains { ($0 as? NSTextField)?.stringValue == "sender@example.com" },
                       "Язык и отправитель должны остаться в настройках")
        }
    }

    private static func finderSplitCommand(_ directory: URL) throws {
        let books = try (1...22).map { try makeFile(directory, name: "book-\($0).epub", bytes: 10_000_000) }
        let single = FinderSendCommand(urls: Array(books.prefix(1)))
        try expect(single.isEnabled && !single.selection.split && single.title == "Отправить на Kindle",
                   "Для одного письма основной пункт должен остаться обычным")
        for (count, label) in [(2, "2 письма"), (5, "5 писем"), (11, "11 писем"), (21, "21 письмо"), (22, "22 письма")] {
            let selected = Array(books.prefix(count))
            let command = FinderSendCommand(urls: selected)
            try expect(command.isEnabled && command.title == "Отправить на Kindle (\(label))" &&
                       command.selection.split && command.selection.urls == selected && command.selection.readerID == nil,
                       "Основная команда должна разбивать подборку для читалки по умолчанию")
        }
        let oversized = try makeFile(directory, name: "oversized.epub", bytes: 18_000_001)
        let blocked = FinderSendCommand(urls: [books[0], oversized])
        try expect(!blocked.isEnabled && !blocked.selection.split && blocked.title == "Отправить на Kindle (файл больше 18 МБ)",
                   "Один слишком большой файл должен блокировать отправку и показывать причину")
    }

    private static func finderMenuActions(_ directory: URL) throws {
        let file = try makeFile(directory, name: "test.epub")
        let command = FinderSendCommand(urls: [file])
        let target = NSApplication.shared
        let send = #selector(NSApplication.hide(_:))
        let menu = command.makeMenu(target: target, send: send, selectionTag: 17)
        try expect(menu.numberOfItems == 1 && menu.items.first?.title == "Отправить на Kindle" &&
                   menu.items.first?.action == send && menu.items.first?.isEnabled == true &&
                   menu.items.first?.tag == 17,
                   "Меню должно содержать только команду отправки с сохранённым тегом")
        let noSelection = FinderSendCommand(urls: [])
            .makeMenu(target: target, send: send, selectionTag: 1)
        try expect(noSelection.items.isEmpty, "Пустое выделение не должно создавать пункт отправки")
        let unsupported = try makeFile(directory, name: "invalid.zip")
        let saved = AppLanguage.current
        defer { AppLanguage.current = saved }
        var commands = FinderMenuSelections()
        for language in AppLanguage.allCases {
            AppLanguage.current = language
            for kind in [FIMenuKind.toolbarItemMenu, .contextualMenuForItems] {
                for empty: [URL]? in [[], nil] {
                    guard let item = commands.menu(for: kind, urls: [file], target: target, send: send)?.items.first else {
                        throw TestFailure(message: "Нет команды для выбранной книги")
                    }
                    try expect(item.isEnabled && commands.selection(for: item.tag)?.urls == [file],
                               "Команда должна использовать текущее выделение")
                    let cleared = commands.menu(for: kind, urls: empty, target: target, send: send)
                    try expect(cleared == nil && commands.selection(for: item.tag) == nil,
                               "Без выделения скрыть команду и забыть тег предыдущей книги")
                }
                let mixed = commands.menu(for: kind, urls: [file, unsupported], target: target, send: send)
                let title = localized("Отправить на Kindle (неверный формат файлов)", "Send to Kindle (invalid file format)")
                try expect(mixed?.numberOfItems == 1 && mixed?.items.first?.isEnabled == false &&
                           mixed?.items.first?.title == title && mixed?.items.first?.toolTip == nil,
                           "При неверном формате оставить только отключённую команду без подсказки")
            }
        }
    }

    private static func supportedFiles(_ directory: URL) throws {
        let formats = ["epub", "pdf", "doc", "docx", "txt", "rtf", "html", "htm", "jpeg", "jpg", "png", "gif", "bmp"]
        try expect(KindleSelection.supportedFormats == formats.map { $0.uppercased() }, "Список форматов Kindle изменился")
        for ext in formats {
            for (index, suffix) in [ext, ext.uppercased(), ext.prefix(1).uppercased() + ext.dropFirst()].enumerated() {
                let file = try makeFile(directory, name: "test.\(index).\(suffix)")
                let plan = KindleSelection.plan(for: [file])
                try expect(plan.batches == [[file]] && plan.problem == nil && FinderSendCommand(urls: [file]).isEnabled,
                           "Расширение \(suffix) должно приниматься независимо от регистра")
            }
        }
    }

    private static func unsupportedFiles(_ directory: URL) throws {
        let original = AppLanguage.current
        defer { AppLanguage.current = original }
        let good = try makeFile(directory, name: "good.EPub", bytes: 10_000_000)
        let next = try makeFile(directory, name: "next.pdf", bytes: 10_000_000)
        let invalid = try ["book.fb2", "file", "other.MOBI", "book.epub.zip", ".pdf", "trailing."].map {
            try makeFile(directory, name: $0)
        }
        let oversized = try makeFile(directory, name: "large.pdf", bytes: 18_000_001)
        for language in AppLanguage.allCases {
            AppLanguage.current = language
            let title = localized("Отправить на Kindle (неверный формат файлов)", "Send to Kindle (invalid file format)")
            for selection in invalid.map({ [$0] }) + [[good] + invalid, invalid + [good], [good, next, invalid[0]], [oversized, invalid[0]]] {
                let bad = selection.filter { invalid.contains($0) }
                let plan = KindleSelection.plan(for: selection)
                let command = FinderSendCommand(urls: selection)
                let item = command.makeMenu(target: NSApplication.shared, send: #selector(NSApplication.hide(_:)), selectionTag: 1).items[0]
                try expect(!command.isEnabled && !command.selection.split && !item.isEnabled && item.title == title &&
                           plan.batches.isEmpty && plan.unsupportedFiles == bad && !KindleSelection.plan(for: selection).canSend(allowSplit: false) &&
                           item.toolTip == nil,
                           "Неверный формат должен блокировать всё выделение до обращения к Почте, \(selection)")
            }
        }
    }

    private static func sendNotices(_ directory: URL) throws {
        let saved = AppLanguage.current
        defer { AppLanguage.current = saved }
        for language in [AppLanguage.russian, .english] {
            AppLanguage.current = language
            let ru = language == .russian
            let retry = ru ? "Попробуй отправить ещё раз." : "Try sending again."
            let failed = SendNotice(.failed)
            try expect(failed.title == (ru ? "Не удалось отправить книги" : "Couldn’t send books") &&
                       failed.details == retry, "Короткая ошибка отправки")
            let reader = SendNotice(.readerUnavailable)
            try expect(reader.title == (ru ? "Читалка недоступна" : "Kindle unavailable") &&
                       reader.details == (ru ? "Проверь адрес Kindle в настройках приложения." : "Check the Kindle address in the app settings."),
                       "Проверка адреса недоступной читалки")
            let unknown = SendNotice(.unknown)
            try expect(unknown.title == (ru ? "Не удалось подтвердить отправку" : "Couldn’t confirm sending") &&
                       unknown.details == (ru ? "Проверь папку «Отправленные» в «Почте»." : "Check the Sent mailbox in Mail."),
                       "Неизвестный результат без подтверждённых писем")
            try expect(SendNotice(.permission).details.contains(ru ? "Автоматизация" : "Automation"), "Доступ к Почте")
            for reason in [SendNotice.Reason.filesChanged, .selectionTooLarge] {
                let notice = SendNotice(reason)
                try expect(notice.title == failed.title && notice.details == failed.details,
                           "До передачи писем ошибки выбора должны совпадать с общей ошибкой")
            }
            for (accepted, total) in [(1, 3), (2, 5), (11, 12)] {
                let title = ru ? "«Почта» приняла \(accepted) из \(total) писем" : "Mail accepted \(accepted) of \(total) emails"
                let details = ru
                    ? "Проверь папки «Исходящие» и «Отправленные», чтобы не отправить книги дважды."
                    : "Check Outbox and Sent in Mail to avoid sending the books twice."
                for reason in [SendNotice.Reason.failed, .unknown, .filesChanged, .permission, .selectionTooLarge, .readerUnavailable] {
                    let partial = SendNotice(reason, accepted: accepted, total: total)
                    try expect(partial.title == title && partial.details == details,
                               "Единый диалог частичной передачи с фактическими счётчиками")
                }
            }
        }
    }

    private static func recheckAfterFinder(_ directory: URL) throws {
        let saved = AppLanguage.current
        defer { AppLanguage.current = saved }
        let book = try makeFile(directory, name: "grow.epub", bytes: 9_000_000)
        let other = try makeFile(directory, name: "other.pdf", bytes: 9_000_000)
        let request = FinderSendCommand(urls: [book, other]).selection
        let handle = try FileHandle(forWritingTo: book)
        defer { try? handle.close() }
        try handle.truncate(atOffset: 9_000_001)
        let changed = KindleSelection.plan(for: request.urls)
        try expect(!changed.canSend(allowSplit: request.split) && changed.canSend(allowSplit: true),
                   "Не разбивать без выбора в Finder")
        try handle.truncate(atOffset: 18_000_001)
        for language in [AppLanguage.russian, .english] {
            AppLanguage.current = language
            let command = FinderSendCommand(urls: request.urls)
            try expect(!command.isEnabled && command.title.contains(language == .russian ? "18 МБ" : "18 MB")
                       && !KindleSelection.plan(for: request.urls).canSend(allowSplit: true), "Лимит в отключённом меню")
        }
        do {
            _ = try FinderRequest.write(.init(urls: Array(repeating: book, count: 3000)), in: directory)
            try expect(false, "Слишком длинный запрос")
        } catch FinderRequest.WriteError.selectionTooLarge {}
    }

    private static func emptySelection(_ directory: URL) throws {
        let plan = KindleSelection.plan(for: [])
        try expect(plan.problem == nil && !plan.canSend(allowSplit: true), "Пустое выделение не отправляется и не требует подсказки")
    }

    private static func invalidSelection(_ directory: URL) throws {
        let book = try makeFile(directory, name: "книга.epub")
        let empty = try makeFile(directory, name: "empty.epub", bytes: 0)
        let missing = directory.appendingPathComponent("missing.epub")
        let link = directory.appendingPathComponent("link.epub")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: book)
        let remote = try URL("https://example.com/book.epub", strategy: .url)
        let large = try makeFile(directory, name: "large.pdf", bytes: 18_000_001)
        let saved = AppLanguage.current
        defer { AppLanguage.current = saved }
        var commands = FinderMenuSelections()
        for language in AppLanguage.allCases {
            AppLanguage.current = language
            let unavailable = localized("Отправить на Kindle", "Send to Kindle")
            let oversized = localized("Отправить на Kindle (файл больше 18 МБ)", "Send to Kindle (file larger than 18 MB)")
            for invalid in [directory, empty, missing, link, remote, large, directory.appendingPathComponent("gone")] {
                for urls in [[invalid], [book, invalid]] {
                    let plan = KindleSelection.plan(for: urls)
                    try expect(!plan.canSend(allowSplit: true) && plan.batches.isEmpty, "Запрещено частично отправлять выделение с \(invalid)")
                    for kind in [FIMenuKind.toolbarItemMenu, .contextualMenuForItems] {
                        let menu = commands.menu(for: kind, urls: urls, target: NSApplication.shared, send: #selector(NSApplication.hide(_:)))
                        let item = menu?.items.first
                        try expect(menu?.numberOfItems == 1 && item?.isEnabled == false && item?.toolTip == nil &&
                                   item?.title == (invalid == large ? oversized : unavailable),
                                   "Причина нужна для превышения лимита, для недоступного файла оставить только команду")
                    }
                }
            }
        }
    }

    private static func acceptsByteLimit(_ directory: URL) throws {
        let first = try makeFile(directory, name: "first.epub", bytes: 10_000_000)
        let second = try makeFile(directory, name: "second.pdf", bytes: 8_000_000)
        let plan = KindleSelection.plan(for: [first, second])
        try expect(plan.problem == nil && plan.batches == [[first, second]], "18 МБ должны помещаться")
    }

    private static func rejectsOversizedFile(_ directory: URL) throws {
        let file = try makeFile(directory, name: "large.pdf", bytes: 18_000_001)
        let plan = KindleSelection.plan(for: [file])
        try expect(plan.problem != nil && plan.batches.isEmpty, "Файл на байт больше лимита должен быть отклонён")
    }

    private static func splitsBySize(_ directory: URL) throws {
        let first = try makeFile(directory, name: "first.epub", bytes: 10_000_000)
        let second = try makeFile(directory, name: "second.pdf", bytes: 8_000_001)
        let third = try makeFile(directory, name: "third.epub")
        let plan = KindleSelection.plan(for: [first, second, third])
        try expect(plan.problem == nil && !plan.canSend(allowSplit: false) && plan.canSend(allowSplit: true), "Отправка одним письмом должна быть недоступна")
        try expect(plan.batches == [[first], [second, third]], "Ожидаются два письма в порядке выделения")
    }

    private static func splitsByCount(_ directory: URL) throws {
        let files = try (1...26).map { try makeFile(directory, name: "Book \($0).epub") }
        let firstBatch = Array(files.prefix(25))
        let allowed = KindleSelection.plan(for: firstBatch)
        try expect(allowed.problem == nil && allowed.batches == [firstBatch], "Ожидается письмо с 25 файлами")
        let split = KindleSelection.plan(for: files)
        try expect(split.problem == nil && !split.canSend(allowSplit: false) && split.canSend(allowSplit: true) && split.batches == [firstBatch, Array(files.suffix(1))], "Ожидаются письма с 25 и 1 файлами")
    }

    private static func checksFreshFileSize(_ directory: URL) throws {
        let file = try makeFile(directory, name: "book.epub")
        let input = [file]
        try expect(KindleSelection.plan(for: input).canSend(allowSplit: false), "Исходный файл должен пройти проверку")
        let handle = try FileHandle(forWritingTo: file)
        defer { try? handle.close() }
        try handle.truncate(atOffset: 18_000_001)
        try expect(!KindleSelection.plan(for: input).canSend(allowSplit: false), "Повторная проверка должна увидеть новый размер")
    }

    private static func validatesReaderAddresses(_ directory: URL) throws {
        for address in ["reader@kindle.com", "reader+books@FREE.KINDLE.COM"] {
            try expect(KindleReader.accepts(address), "Отклонён адрес \(address)")
        }
        for address in ["", "@kindle.com", "reader@example.com", "reader@kindle.com.example.com",
                        "reader one@kindle.com", "reader@@kindle.com", "reader@kindle.com,other@kindle.com"] {
            try expect(!KindleReader.accepts(address), "Принят некорректный адрес \(address)")
        }
    }

    private static func usesSelectedReader(_ directory: URL) throws {
        let first = KindleReader(name: "Первая", address: "first@kindle.com")
        let second = KindleReader(name: "Вторая", address: "second@kindle.com")
        let readers = KindleReaders(devices: [first, second], defaultID: second.id)
        try expect(readers.defaultReader == second, "Ожидается выбранная вторая читалка")
    }

    private static func fallsBackToFirstReader(_ directory: URL) throws {
        let first = KindleReader(name: "Первая", address: "first@kindle.com")
        let missing = UUID()
        for defaultID in [nil, missing] {
            let readers = KindleReaders(devices: [first], defaultID: defaultID)
            try expect(readers.defaultReader == first, "Ожидается первая доступная читалка")
        }
        try expect(KindleReaders(devices: [], defaultID: missing).defaultReader == nil, "Список пуст")
    }

    private static func storedRecipient(_ directory: URL) throws {
        let file = directory.appendingPathComponent("readers.json")
        let old = "old@kindle.com"
        let legacy = try KindleReaders.load(from: file, legacyAddress: old)
        let again = try KindleReaders.load(from: file, legacyAddress: old)
        try expect(legacy.destination(for: nil)?.address == old && legacy.defaultID == again.defaultID,
                   "Старая читалка доступна только при отсутствии файла списка")
        try Data("invalid".utf8).write(to: file)
        try expectRejected { _ = try KindleReaders.load(from: file, legacyAddress: old) }
        let invalid = KindleReader(name: "Invalid", address: "bad@example.org")
        let valid = KindleReader(name: "OK", address: "ok@kindle.com")
        let saved = KindleReaders(devices: [valid, invalid], defaultID: invalid.id)
        try JSONEncoder().encode(saved).write(to: file)
        let loaded = try KindleReaders.load(from: file, legacyAddress: old)
        try expect(loaded.destination(for: nil) == nil && loaded.destination(for: invalid.id) == nil &&
                   loaded.destination(for: valid.id) == valid, "Не подменять неверный адрес другим")
        var copy = valid
        copy.address = old
        try expect(KindleReaders(devices: [valid, copy], defaultID: valid.id).destination(for: valid.id) == nil &&
                   KindleReaders(devices: [valid], defaultID: UUID()).destination(for: nil) == nil,
                   "Не отправлять на неоднозначный или пропавший адрес")
    }

    private static func queuedRecipient(_ directory: URL) throws {
        let a = KindleReader(name: "A", address: "a@kindle.com")
        let b = KindleReader(name: "B", address: "b@kindle.com")
        var readers = KindleReaders(devices: [a, b], defaultID: a.id)
        var queue = SendQueue()
        let request = FinderRequest.Selection(urls: [directory.appendingPathComponent("test.epub")])
        let now = ContinuousClock.now
        try expect(queue.enqueue(request, readers: readers, now: now) && queue.first?.matches(readers) == true,
                   "Получатель должен быть определён при постановке в очередь")
        try expect(!queue.enqueue(request, readers: readers, now: now), "Не дублировать активную команду")
        var duplicates = SendQueue()
        let bURL = directory.appendingPathComponent("second.epub")
        let repeated = FinderRequest.Selection(urls: request.urls + [bURL] + request.urls)
        try expect(duplicates.enqueue(repeated, readers: readers) && duplicates.first?.selection.urls == request.urls + [bURL],
                   "Один путь в одном запросе передаётся только один раз с сохранением порядка")
        readers.defaultID = b.id
        try expect(queue.first?.matches(readers) == false, "Не перенаправлять книги другой читалке")
        readers.defaultID = a.id
        readers.devices[0].address = "changed@kindle.com"
        try expect(queue.first?.matches(readers) == false, "Даже при прежнем ID адрес нужно сверять")
        readers.devices[0] = a
        queue.complete(accepted: false, now: now)
        try expect(queue.enqueue(request, readers: readers, now: now), "Разрешить повтор неподтверждённой команды")
        queue.complete(accepted: true, now: now)
        try expect(!queue.enqueue(request, readers: readers, now: now) &&
                   queue.enqueue(request, readers: readers, now: now + .seconds(6)), "Сохранить прежнее окно защиты от повтора")
    }

    private static func failedDraft(_ directory: URL) throws {
        let saved = AppLanguage.current
        defer { AppLanguage.current = saved }
        AppLanguage.current = .russian
        let reader = KindleReader(name: "A", address: "a@kindle.com")
        let readers = KindleReaders(devices: [reader], defaultID: reader.id)
        let controller = KindleSettingsWindow(readers: readers, senderAddress: "mail@example.org", closesMail: false)
        controller.onSaveReaders = { _ in throw CocoaError(.fileWriteNoPermission) }
        guard let window = controller.window, let content = window.contentView,
              let form = addressForm(in: content),
              let field = form.subviews.compactMap({$0 as? NSTextField}).first(where: { $0.stringValue == reader.address })
        else { throw TestFailure(message: "Нет поля получателя") }
        controller.show()
        defer { window.orderOut(nil) }
        field.stringValue = "draft@kindle.com"
        controller.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: field))
        try clickEmptySettingsSpace(in: window)
        try expect(controller.hasKindleAddressDraft && !controller.matchesSavedReader(reader), "Черновик не разрешает отправку")
        AppLanguage.current = .english
        let en = KindleSettingsWindow(readers: readers, senderAddress: "mail@example.org", closesMail: false, replacing: controller)
        let labels = window.contentView.flatMap { addressForm(in: $0) }?.subviews.compactMap { $0 as? NSTextField } ?? []
        try expect(labels.contains { $0.stringValue == SettingsFailure.inlineMessage } && en.hasKindleAddressDraft,
                   "Смена языка не должна превращать ошибку записи в ошибку формата")
        en.selectKindleAddress(reader.address)
        try expect(en.matchesSavedReader(reader), "Явный выбор сохранённого адреса снимает блокировку")
    }

    private static func independentRequests(_ directory: URL) throws {
        let a = try makeFile(directory, name: "a.epub")
        let b = try makeFile(directory, name: "b.pdf")
        func request(_ url: URL) throws -> URL {
            try FinderRequest.write(.init(urls: [url]), in: directory)
        }
        let future = try request(a)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: 3600)], ofItemAtPath: future.path)
        let result = try FinderRequest.readSelections([request(a), future, request(b)], in: directory)
        try expect(result.failed && !result.missing && result.selections.map(\.urls) == [[a], [b]],
                   "Не принимать будущий запрос и не терять последующие")
        let expired = try request(a)
        let other = try makeFile(directory, name: "other.kindle-request")
        for file in [expired, other] {
            try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -90000)], ofItemAtPath: file.path)
        }
        FinderRequest.pruneExpired(in: directory)
        try expect(!FileManager.default.fileExists(atPath: expired.path) && FileManager.default.fileExists(atPath: other.path) &&
                   FileManager.default.fileExists(atPath: future.path), "Удалять только старые собственные запросы")
    }

    private static func lateReceipt(_ directory: URL) throws {
        for receipt in [MailDeliveryReport.State.sent, .rejected] {
            var report = MailDeliveryReport(expected: 1)
            for _ in 0..<8 { report.record([.copy]) }
            try expect(report.hasStableCopies && !report.finished && !report.canCloseMail, "Копия не завершает ожидание")
            report.record([receipt])
            try expect(report.finished && report.canCloseMail == (receipt == .sent), "Учесть поздний отчёт")
        }
    }

    private static func usesRequestedReader(_ directory: URL) throws {
        let first = KindleReader(name: "Первая", address: "first@kindle.com")
        let second = KindleReader(name: "Вторая", address: "second@kindle.com")
        let readers = KindleReaders(devices: [first, second], defaultID: second.id)
        try expect(readers.destination(for: nil) == second, "Обычное меню использует адрес по умолчанию")
        try expect(readers.destination(for: first.id) == first, "Явный выбор использует адрес другой читалки")
        try expect(readers.destination(for: UUID()) == nil, "Удалённую читалку нельзя подменять другой")
    }

    private static func tracksDelivery(_ directory: URL) throws {
        var delivery = MailDeliveryReport(expected: 2)
        delivery.record([.pending, .outbox])
        try expect(delivery.hasOutbox && !delivery.isSent, "Исходящие ещё не означают, что письмо отправлено")
        delivery.record([.sent])
        try expect(!delivery.isSent, "Неполный ответ не подтверждает отправку")
        delivery.record([.sent, .pending])
        try expect(!delivery.hasOutbox && !delivery.isSent, "Отправлена только часть писем")
        delivery.record([.pending, .sent])
        try expect(!delivery.isSent, "Нельзя объединять частичные ответы разных проверок")
        for _ in 0..<3 { delivery.record([.copy, .copy]) }
        try expect(!delivery.finished && !delivery.canCloseMail && !delivery.isSent, "Копия не означает успех")
        delivery.record([.sent, .sent])
        try expect(delivery.isSent && delivery.canCloseMail, "Все письма подтверждены")
        delivery.record([.rejected, .sent])
        delivery.record([.sent, .sent])
        try expect(!delivery.isSent && !delivery.canCloseMail && delivery.hasRejection, "Отказ окончателен")
    }

    private static func mailSnapshots(_ directory: URL) throws {
        try expect(MailAutomation.Submission.result("rejected") == .rejected &&
                   MailAutomation.Submission.result("queued") == .queued &&
                   MailAutomation.Submission.result(nil) == .unknown &&
                   MailAutomation.Submission.result("sent") == .unknown, "Ответ на send не подтверждает успех")
        var items = [MailTracking(recipient: "reader@kindle.com")]
        func read(_ row: String) -> [MailDeliveryReport.State] {
            let code = "return {{\"\(items[0].subject)\", \(row)}}"
            guard let reply = NSAppleScript(source: code)?.executeAndReturnError(nil) else { return [] }
            return MailAutomation.decodeSnapshot(reply, for: &items)
        }
        try expect(read("1, 1, 0, true, \"abc@example.org\"") == [.conflict] &&
                   read("1, 0, 1, true, \"\"") == [.conflict] &&
                   read("2, 0, 0, true, \"\"") == [.conflict] &&
                   read("1, 0, 0, false, \"\"") == [.conflict] &&
                   read("0, 1, 0, true, \"\"") == [.outbox] &&
                   read("1, 0, 0, true, \"abc@example.org\"") == [.copy] &&
                   read("1, 0, 0, true, \"other@example.org\"") == [.conflict] &&
                   read("1, 0") == [.conflict] && items.first?.messageID == "abc@example.org",
                   "Проверяем все папки, адрес, формат и идентификатор")
    }

    private static func lateReports(_ directory: URL) throws {
        let item = MailTracking(recipient: "reader@kindle.com", messageID: "abc@example.org")
        let report = """
        Content-Type: multipart/report;
          report-type=delivery-status; boundary="test"

        --test
        Content-Type: text/plain

        failed
        --test
        Content-Type: message/delivery-status

        Reporting-MTA: dns; mail.example.org

        Final-Recipient: rfc822; reader@kindle.com
        Action: failed
        Status: 5.7.1

        --test
        Content-Type: text/rfc822-headers

        Message-ID: <abc@example.org>

        --test--
        """
        let failure = MailDeliveryNotice.parse(report.replacingOccurrences(of: "\n", with: "\r\n"))
        let success = MailDeliveryNotice.parse(report.replacingOccurrences(of: "failed", with: "delivered")
            .replacingOccurrences(of: "5.7.1", with: "2.0.0"))
        func resolve(_ reports: [MailDeliveryNotice], _ state: MailDeliveryReport.State = .copy) -> MailDeliveryReport.State {
            MailDeliveryNotice.resolve(state, for: item, notices: reports)
        }
        try expect(resolve(success) == .sent && resolve(success, .conflict) == .conflict &&
                   resolve(success + failure) == .rejected && resolve(failure, .pending) == .rejected &&
                   resolve(MailDeliveryNotice.parse(report.replacingOccurrences(of: "reader@", with: "other@"))) == .copy &&
                   resolve(MailDeliveryNotice.parse(report.replacingOccurrences(of: "abc@", with: "other@"))) == .copy &&
                   resolve(MailDeliveryNotice.parse(report.replacingOccurrences(of: "5.7.1", with: "4.7.1"))) == .conflict &&
                   MailDeliveryNotice.parse("failed abc@example.org reader@kindle.com").isEmpty,
                   "Учитываем только связанный с письмом отчёт, отказ важнее подтверждения")
        var history = KindleSendHistory()
        history.add([directory.appendingPathComponent("file.epub")], to: item.recipient, status: .handedOff, subject: item.subject)
        try expect(history.record([resolve(success)], tracking: [item]), "Сохранить подтверждение")
        let data = try JSONEncoder().encode(history)
        var restored = try JSONDecoder().decode(KindleSendHistory.self, from: data)
        let tracked = restored.tracked
        try expect(tracked.first?.messageID == item.messageID && restored.entries.first?.status == .sent &&
                   restored.record([resolve(failure)], tracking: tracked) &&
                   !restored.record([.sent], tracking: tracked) && restored.entries.first?.status == .notSent,
                   "Поздний отказ должен исправить статус и после перезапуска")
        var archive = try JSONSerialization.jsonObject(with: data) as! [String: Any]
        archive.removeValue(forKey: "receiptBased")
        let old = try JSONDecoder().decode(KindleSendHistory.self, from: JSONSerialization.data(withJSONObject: archive))
        try expect(old.entries.first?.status == .unconfirmed && old.entries.first?.subject == item.subject,
                   "Старая отметка по копии не удостоверяет отправку")
    }

    private static func preservesReaderSettings(_ directory: URL) throws {
        let first = KindleReader(name: "Первая", address: "first@kindle.com")
        let second = KindleReader(name: "Вторая", address: "second@kindle.com")
        let original = KindleReaders(devices: [first, second], defaultID: second.id)
        let restored = try JSONDecoder().decode(KindleReaders.self, from: JSONEncoder().encode(original))
        try expect(restored.devices == original.devices, "Список должен сохраниться в прежнем порядке")
        try expect(restored.defaultID == second.id && restored.defaultReader == second, "Выбор читалки должен сохраниться")
    }

    private static func roundTripsFinderRequest(_ directory: URL) throws {
        let first = try makeFile(directory, name: "Первая книга.epub")
        let second = try makeFile(directory, name: "Вторая книга.pdf")
        let reader = UUID()
        let input = FinderRequest.Selection(urls: [first, second], readerID: reader, split: true)
        let request = try FinderRequest.write(input, in: directory)
        let output = try FinderRequest.consume(request, in: directory)
        try expect(output.urls == input.urls && output.readerID == reader && output.split, "Запрос должен передать файлы, читалку и разбиение")
        try expect(!FileManager.default.fileExists(atPath: request.path), "Обработанный запрос должен быть удалён")
        try expectRejected { _ = try FinderRequest.consume(request, in: directory) }
    }

    private static func routesCopiedFinderMenuItem(_ directory: URL) throws {
        let book = try makeFile(directory, name: "test.epub")
        let reader = UUID()
        var commands = FinderMenuSelections()
        let original = NSMenuItem(title: "Выбрать Kindle", action: nil, keyEquivalent: "")
        original.tag = commands.add(.init(urls: [book], readerID: reader, split: true))
        let delivered = NSMenuItem(title: original.title, action: original.action, keyEquivalent: "")
        delivered.tag = original.tag
        let request = commands.selection(for: delivered.tag)
        try expect(delivered.representedObject == nil && request?.urls == [book] &&
                   request?.readerID == reader && request?.split == true,
                   "Копия Finder должна передать выбор только по тегу")
        commands.beginMenu()
        let latest = commands.add(.init(urls: [book]))
        try expect(latest != original.tag && commands.selection(for: original.tag) == nil,
                   "Команда старого меню не должна отправлять файлы по новому запросу")
        try expect(commands.selection(for: latest)?.split == false, "Обычная команда сохраняет исходный режим отправки")
    }

    private static func consumesLegacyRequest(_ directory: URL) throws {
        let book = try makeFile(directory, name: "book.epub")
        let request = directory.appendingPathComponent(UUID().uuidString).appendingPathExtension("kindle-request")
        try JSONEncoder().encode([book.path]).write(to: request)
        let output = try FinderRequest.consume(request, in: directory)
        try expect(output.urls == [book] && output.readerID == nil && !output.split, "Старый запрос должен использовать читалку по умолчанию без разбиения")
    }

    private static func rejectsStaleRequest(_ directory: URL) throws {
        let book = try makeFile(directory, name: "book.epub")
        let request = try FinderRequest.write(.init(urls: [book]), in: directory)
        try FileManager.default.setAttributes(
            [.modificationDate: Date(timeIntervalSinceNow: -180)],
            ofItemAtPath: request.path
        )
        try expectRejected { _ = try FinderRequest.consume(request, in: directory) }
        try expect(FileManager.default.fileExists(atPath: request.path), "Просроченный запрос не должен быть перемещён")
    }

    private static func rejectsForeignRequest(_ directory: URL) throws {
        let request = directory.appendingPathComponent(UUID().uuidString).appendingPathExtension("kindle-request")
        try JSONEncoder().encode(["/tmp/book.epub"]).write(to: request)
        try expectRejected { _ = try FinderRequest.consume(request) }
        try expect(FileManager.default.fileExists(atPath: request.path), "Посторонний файл должен остаться на месте")
    }
}
