import Core
import SwiftUI
import UIKit

/// 2.3.1 "Share Plan": draws a Cook Together timeline (dishes, start times,
/// steps, serve time) as a multi-page US Letter PDF or one tall PNG, with
/// the "Planned with Cleaver Kitchen" footer on every page. Drawn with
/// `ImageRenderer`, so the PDF keeps real, selectable text; the footer link
/// is clickable in the PDF. Always light, fixed type sizes, so a shared plan
/// looks the same from any device or setting.
@MainActor
enum CookPlanShareRenderer {
    enum RenderError: LocalizedError {
        case emptyPlan, couldNotCreateFile
        var errorDescription: String? {
            switch self {
            case .emptyPlan: String(localized: "There's nothing in this plan to share yet.")
            case .couldNotCreateFile: String(localized: "Cleaver Kitchen couldn't create the file. Please try again.")
            }
        }
    }

    static var contentWidth: CGFloat { CGFloat(CookPlanShare.pageWidth - 2 * CookPlanShare.margin) }
    private static var pageSize: CGSize { CGSize(width: CookPlanShare.pageWidth, height: CookPlanShare.pageHeight) }

    /// A fresh folder per share so the file keeps its friendly name.
    private static func outputURL(title: String, ext: String) throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("SharedPlans", isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent(CookPlanShare.localizedFileBaseName(title: title)).appendingPathExtension(ext)
    }

    /// Height a view takes at the page's content width.
    static func measure<V: View>(_ view: V) -> CGFloat {
        let renderer = ImageRenderer(content: styled(view.frame(width: contentWidth, alignment: .leading)))
        var height: CGFloat = 0
        renderer.render { size, _ in height = size.height }
        return height
    }

    private static func styled<V: View>(_ view: V) -> some View {
        view
            .environment(\.colorScheme, .light)
            .dynamicTypeSize(.large)
            .environment(\.locale, .current)
    }

    /// Row ranges per page for `plan`.
    static func pages(for plan: CookPlan, title: String) -> [Range<Int>] {
        let header = measure(SharePlanHeader(plan: plan, title: title))
        let continued = measure(SharePlanContinuedHeader(title: title))
        let rows = plan.items.map { Double(measure(SharePlanRow(item: $0))) }
        let reserved = CookPlanShare.margin + CookPlanShare.footerHeight + SharePlanPage.bottomPadding + 8
        return CookPlanShare.paginate(
            rowHeights: rows,
            firstPageCapacity: CookPlanShare.pageHeight - reserved - Double(header),
            pageCapacity: CookPlanShare.pageHeight - reserved - Double(continued)
        )
    }

    /// Multi-page PDF. Returns its file URL.
    static func renderPDF(plan: CookPlan, title: String) throws -> URL {
        guard !plan.isEmpty else { throw RenderError.emptyPlan }
        let url = try outputURL(title: title, ext: "pdf")
        var mediaBox = CGRect(origin: .zero, size: pageSize)
        let info: [CFString: Any] = [
            kCGPDFContextTitle: title,
            kCGPDFContextCreator: "Cleaver Kitchen",
            kCGPDFContextSubject: "\(CookPlanShare.localizedFooterText) \(CookPlanShare.appStoreURL.absoluteString)",
        ]
        guard let pdf = CGContext(url as CFURL, mediaBox: &mediaBox, info as CFDictionary) else {
            throw RenderError.couldNotCreateFile
        }
        let ranges = pages(for: plan, title: title)
        for (index, range) in ranges.enumerated() {
            let page = SharePlanPage(
                plan: plan, title: title, rows: Array(plan.items[range]),
                pageNumber: index + 1, pageCount: ranges.count
            )
            let renderer = ImageRenderer(content: styled(page.frame(width: pageSize.width, height: pageSize.height)))
            renderer.render { _, draw in
                pdf.beginPDFPage(nil)
                draw(pdf)
                // PDF space is bottom-up: the footer sits just above the bottom padding.
                let linkRect = CGRect(
                    x: CookPlanShare.margin, y: SharePlanPage.bottomPadding,
                    width: CookPlanShare.pageWidth - 2 * CookPlanShare.margin, height: CookPlanShare.footerHeight
                )
                pdf.setURL(CookPlanShare.appStoreURL as CFURL, for: linkRect)
                pdf.endPDFPage()
            }
        }
        pdf.closePDF()
        debugExport(url)
        return url
    }

    /// One tall PNG of the whole plan (for Messages and social).
    static func renderImage(plan: CookPlan, title: String) throws -> URL {
        guard !plan.isEmpty else { throw RenderError.emptyPlan }
        let url = try outputURL(title: title, ext: "png")
        let view = SharePlanLongImage(plan: plan, title: title).frame(width: pageSize.width)
        let renderer = ImageRenderer(content: styled(view))
        let height = measureFull(view)
        // About 2x, but keep very long plans under ~16k pixels tall.
        renderer.scale = max(1, min(2, 16_000 / max(height, 1)))
        renderer.isOpaque = true
        guard let data = renderer.uiImage?.pngData() else { throw RenderError.couldNotCreateFile }
        try data.write(to: url, options: .atomic)
        debugExport(url)
        return url
    }

    private static func measureFull<V: View>(_ view: V) -> CGFloat {
        var height: CGFloat = 0
        ImageRenderer(content: styled(view)).render { size, _ in height = size.height }
        return height
    }

    /// Debug / UI tests: `-SharePlanExportDir <folder>` also copies every
    /// rendered file there (the 2.3.1 handoff sample PDF comes from this).
    private static func debugExport(_ url: URL) {
#if DEBUG
        guard let dir = UserDefaults.standard.string(forKey: "SharePlanExportDir"), !dir.isEmpty else { return }
        let folder = URL(fileURLWithPath: dir, isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let target = folder.appendingPathComponent(url.lastPathComponent)
        try? FileManager.default.removeItem(at: target)
        try? FileManager.default.copyItem(at: url, to: target)
#endif
    }
}

// MARK: - Printed views

private let ink = Color(red: 0.13, green: 0.12, blue: 0.11)
private let subtle = Color(red: 0.42, green: 0.40, blue: 0.38)
private let brand = Color(red: 0.86, green: 0.40, blue: 0.10)

/// Plan title, serve / start times and the dish list (first page only).
struct SharePlanHeader: View {
    let plan: CookPlan
    let title: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("COOK TOGETHER PLAN")
                .font(.system(size: 10, weight: .heavy))
                .kerning(1.2)
                .foregroundStyle(brand)
            Text(title)
                .font(.system(size: 24, weight: .bold))
                .foregroundStyle(ink)
            Text(plan.serveTime.formatted(date: .complete, time: .omitted))
                .font(.system(size: 11))
                .foregroundStyle(subtle)
            HStack(spacing: 18) {
                if plan.hasMakeAhead {
                    summary(String(localized: "Make ahead"), CookPlanStyle.dayClock(plan.startTime, serve: plan.serveTime))
                }
                summary(String(localized: "Start cooking"), CookPlanStyle.clock(plan.cookingStartTime))
                summary(String(localized: "Serve", comment: "Serve time label on a shared plan"), CookPlanStyle.clock(plan.serveTime))
                summary(String(localized: "Cooking time"), CookPlanStyle.duration(Int(plan.cookingDuration)))
                summary(String(localized: "Dishes"), plan.dishes.count.formatted())
            }
            .padding(.top, 4)
            VStack(alignment: .leading, spacing: 4) {
                ForEach(plan.dishes) { dish in
                    HStack(spacing: 8) {
                        Circle().fill(CookPlanStyle.color(forDishAt: dish.dishIndex)).frame(width: 8, height: 8)
                        Text(dish.name)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(ink)
                        Spacer(minLength: 8)
                        Text("\(CookPlanStyle.clock(dish.start)) – \(CookPlanStyle.clock(dish.finish))")
                            .font(.system(size: 10).monospacedDigit())
                            .foregroundStyle(subtle)
                    }
                }
            }
            .padding(10)
            .background(Color(red: 0.98, green: 0.95, blue: 0.90), in: RoundedRectangle(cornerRadius: 8))
            .padding(.top, 4)
            .fixedSize(horizontal: false, vertical: true)
            Text("TIMELINE")
                .font(.system(size: 10, weight: .heavy))
                .kerning(1.2)
                .foregroundStyle(subtle)
                .padding(.top, 8)
        }
        .padding(.bottom, 4)
    }

    private func summary(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label.uppercased())
                .font(.system(size: 8, weight: .bold))
                .foregroundStyle(subtle)
            Text(value)
                .font(.system(size: 15, weight: .bold).monospacedDigit())
                .foregroundStyle(ink)
        }
    }
}

/// Small heading at the top of pages 2+.
struct SharePlanContinuedHeader: View {
    let title: String

    var body: some View {
        Text("\(title) · timeline continued")
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(subtle)
            .padding(.bottom, 8)
    }
}

/// One step of the timeline.
struct SharePlanRow: View {
    let item: CookPlanItem

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .trailing, spacing: 1) {
                Text(CookPlanStyle.clock(item.start))
                    .font(.system(size: 11, weight: .bold).monospacedDigit())
                    .foregroundStyle(ink)
                Text(CookPlanStyle.duration(item.durationSeconds))
                    .font(.system(size: 9))
                    .foregroundStyle(subtle)
            }
            .frame(width: 62, alignment: .trailing)
            RoundedRectangle(cornerRadius: 1.5)
                .fill(CookPlanStyle.color(forDishAt: item.dishIndex))
                .frame(width: 3)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(item.dishName)
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(CookPlanStyle.color(forDishAt: item.dishIndex))
                    Text("Step \(item.stepIndex + 1) of \(item.stepCount)")
                        .font(.system(size: 9))
                        .foregroundStyle(subtle)
                    Text(item.kind == .active ? "Hands-on" : "Hands-free")
                        .font(.system(size: 8, weight: .semibold))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background((item.kind == .active ? Color.red : Color.gray).opacity(0.12), in: Capsule())
                        .foregroundStyle(item.kind == .active ? Color.red.opacity(0.85) : subtle)
                    if item.timer != nil {
                        Image(systemName: "timer").font(.system(size: 9)).foregroundStyle(subtle)
                    }
                }
                Text(item.stepText)
                    .font(.system(size: 11))
                    .foregroundStyle(ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 6)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Color.black.opacity(0.07)).frame(height: 0.5)
        }
        // Never stretch to fill a short last page (the color bar is flexible).
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// "Planned with Cleaver Kitchen · Plan yours free:" + App Store link.
struct SharePlanFooter: View {
    var pageNumber: Int?
    var pageCount: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Rectangle().fill(brand.opacity(0.5)).frame(height: 1)
            HStack(alignment: .firstTextBaseline) {
                Text(CookPlanShare.localizedFooterText)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(ink)
                Spacer()
                if let pageNumber, let pageCount, pageCount > 1 {
                    Text("Page \(pageNumber) of \(pageCount)")
                        .font(.system(size: 9))
                        .foregroundStyle(subtle)
                }
            }
            Text(CookPlanShare.appStoreURL.absoluteString)
                .font(.system(size: 9))
                .foregroundStyle(brand)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(height: CGFloat(CookPlanShare.footerHeight), alignment: .top)
    }
}

/// One US Letter PDF page.
struct SharePlanPage: View {
    static let bottomPadding: Double = 24

    let plan: CookPlan
    let title: String
    let rows: [CookPlanItem]
    let pageNumber: Int
    let pageCount: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if pageNumber == 1 {
                SharePlanHeader(plan: plan, title: title)
            } else {
                SharePlanContinuedHeader(title: title)
            }
            ForEach(rows) { SharePlanRow(item: $0) }
            if pageNumber == pageCount {
                Label("Serve at \(CookPlanStyle.clock(plan.serveTime))", systemImage: "fork.knife")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(ink)
                    .padding(.top, 10)
            }
            Spacer(minLength: 0)
            SharePlanFooter(pageNumber: pageNumber, pageCount: pageCount)
        }
        .padding(.top, CGFloat(CookPlanShare.margin))
        .padding(.horizontal, CGFloat(CookPlanShare.margin))
        .padding(.bottom, CGFloat(Self.bottomPadding))
        .background(Color.white)
    }
}

/// The whole plan in one tall image.
struct SharePlanLongImage: View {
    let plan: CookPlan
    let title: String

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SharePlanHeader(plan: plan, title: title)
            ForEach(plan.items) { SharePlanRow(item: $0) }
            Label("Serve at \(CookPlanStyle.clock(plan.serveTime))", systemImage: "fork.knife")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(ink)
                .padding(.top, 10)
                .padding(.bottom, 18)
            SharePlanFooter()
        }
        .padding(CGFloat(CookPlanShare.margin))
        .background(Color.white)
    }
}
