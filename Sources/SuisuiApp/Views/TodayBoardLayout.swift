import SwiftUI

/// Places Today's three parts: what to do and answer, the day's flow, and
/// everything else. With room the flow stands beside the other two; without it
/// the same views read top to bottom, so nothing loses its state on a resize.
///
/// Expects exactly three subviews, in that order.
struct TodayBoardLayout: Layout {
    let isWide: Bool
    let railWidth: CGFloat
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.replacingUnspecifiedDimensions().width
        let heights = heights(width: width, subviews: subviews)
        let height = isWide
            ? max(heights[0] + spacing + heights[2], heights[1])
            : heights.reduce(0, +) + spacing * 2
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let heights = heights(width: bounds.width, subviews: subviews)
        let mainWidth = mainWidth(in: bounds.width)
        func place(_ index: Int, x: CGFloat, y: CGFloat, width: CGFloat) {
            subviews[index].place(
                at: CGPoint(x: x, y: y),
                proposal: ProposedViewSize(width: width, height: heights[index])
            )
        }
        place(0, x: bounds.minX, y: bounds.minY, width: mainWidth)
        let belowLead = bounds.minY + heights[0] + spacing
        if isWide {
            place(1, x: bounds.minX + mainWidth + spacing, y: bounds.minY, width: railWidth)
            place(2, x: bounds.minX, y: belowLead, width: mainWidth)
        } else {
            place(1, x: bounds.minX, y: belowLead, width: mainWidth)
            place(2, x: bounds.minX, y: belowLead + heights[1] + spacing, width: mainWidth)
        }
    }

    private func mainWidth(in width: CGFloat) -> CGFloat {
        isWide ? max(width - railWidth - spacing, 0) : width
    }

    private func heights(width: CGFloat, subviews: Subviews) -> [CGFloat] {
        precondition(subviews.count == 3, "TodayBoardLayout places a lead, a rail, and a remainder.")
        let main = mainWidth(in: width)
        return subviews.indices.map { index in
            let offered = isWide && index == 1 ? railWidth : main
            return subviews[index].sizeThatFits(ProposedViewSize(width: offered, height: nil)).height
        }
    }
}
