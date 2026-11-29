import SwiftUI

struct GDrawerView<Sidebar: View, Main: View>: UIViewControllerRepresentable {
    let drawer: GDrawer
    let sidebar: Sidebar
    let main: Main

    init(drawer: GDrawer, @ViewBuilder sidebar: () -> Sidebar, @ViewBuilder main: () -> Main) {
        self.drawer = drawer
        self.sidebar = sidebar()
        self.main = main()
    }

    func makeUIViewController(context: Context) -> GDrawerController {
        let controller = GDrawerController(drawer: drawer, sidebar: AnyView(sidebar), main: AnyView(main))
        drawer.controller = controller
        return controller
    }

    func updateUIViewController(_ controller: GDrawerController, context: Context) {
        controller.update(sidebar: AnyView(sidebar), main: AnyView(main))
    }
}
