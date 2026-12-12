import Foundation

enum BriefTemplate: String, CaseIterable {
    case general = "通用"
    case product = "产品开发"
    case video = "视频制作"

    var prompts: [String] {
        switch self {
        case .general: ["想做什么", "背景和参考", "需要交付什么", "怎样算完成"]
        case .product: ["用户和需求", "使用流程", "这次要做的功能", "验收标准"]
        case .video: ["观众和主题", "时长和风格", "素材和参考", "交付内容"]
        }
    }

    /// Append to the note. Re-selecting a template takes the caret back without duplicating it.
    func insertion(in body: String) -> (suffix: String, caret: Int) {
        let labels = prompts.map { $0 + "：" }
        var position = body.startIndex
        var first: String.Index?
        for label in labels {
            guard let range = body[position...].range(of: label, options: .literal) else {
                let gap = body.isEmpty || body.hasSuffix("\n\n") ? "" : (body.hasSuffix("\n") ? "\n" : "\n\n")
                return (gap + labels.joined(separator: "\n"), body.utf16.count + gap.utf16.count + labels[0].utf16.count)
            }
            first = first ?? range.upperBound
            position = range.upperBound
        }
        return ("", (first ?? body.endIndex).utf16Offset(in: body))
    }
}
