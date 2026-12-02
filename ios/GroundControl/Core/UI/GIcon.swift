import Inject
import SwiftUI

enum GSymbol {
    static let check = "checkmark"
    static let xmark = "xmark"
    static let chevronDown = "chevron.down"
    static let chevronUp = "chevron.up"
    static let chevronLeft = "chevron.left"
    static let chevronRight = "chevron.right"
    static let warning = "exclamationmark.triangle.fill"
    static let clock = "clock"
    static let queue = "text.line.last.and.arrowtriangle.forward"
    static let editText = "square.and.pencil"
    static let plus = "plus"
    static let gear = "gearshape"
    static let stop = "stop.fill"
    static let play = "play.fill"
    static let send = "arrow.up"
    static let arrowDown = "arrow.down"
    static let arrowLeft = "arrow.left"
    static let arrowRight = "arrow.right"
    static let copy = "doc.on.doc"
    static let refresh = "arrow.clockwise"
    static let sessions = "bubble.left.and.text.bubble.right"
    static let sessionsFill = "bubble.left.and.text.bubble.right.fill"
    static let schedules = "calendar.badge.clock"
    static let ellipsis = "ellipsis"
    static let trash = "trash"
    static let babysit = "figure.and.child.holdinghands"
    static let bell = "bell"
    static let eye = "eye"
    static let cpu = "cpu"
    static let mac = "laptopcomputer"
    static let link = "link"
    static let qr = "qrcode.viewfinder"
    static let camera = "camera"
    static let folder = "folder"
    static let wrench = "wrench.and.screwdriver"
    static let question = "questionmark"
    static let plan = "list.bullet.clipboard"
    static let sparkle = "sparkle"
    static let unlink = "personalhotspot.slash"
    static let antenna = "dot.radiowaves.left.and.right"
    static let terminal = "terminal"
    static let doc = "doc.text"
    static let pencil = "pencil"
    static let search = "magnifyingglass"
    static let globe = "globe"
    static let checklist = "checklist"
    static let person = "person.2"
    static let photo = "photo"
    static let photos = "photo.on.rectangle"
    static let paperclip = "paperclip"
    static let branch = "arrow.triangle.branch"
    static let group = "square.stack.3d.up"
    static let grip = "line.3.horizontal"
}

struct GIcon: View {
    let name: String
    var size: CGFloat = 13
    var weight: Font.Weight = .semibold

    init(_ name: String, size: CGFloat = 13, weight: Font.Weight = .semibold) {
        self.name = name
        self.size = size
        self.weight = weight
    }

    @ObserveInjection var inject
    var body: some View {
        Image(systemName: name)
            .font(.system(size: size, weight: weight))
        .enableInjection()
    }
}
