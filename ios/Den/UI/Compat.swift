// Stand-ins for SwiftUI features newer than iPadOS 15, for the app built for older iPads
// (DenClassic). On iOS 16 and later each one is the SwiftUI feature itself, so the main
// app (iOS 18 and later) looks and works exactly as before.
import DenServices
import Perception
import SwiftUI

// MARK: Pages

/// Pushes a page onto the nearest PathStack on iPadOS 15, where NavigationLink(value:) doesn't exist.
struct PathPush: @unchecked Sendable {
    let push: (AnyHashable) -> Void
}

private struct PathPushKey: EnvironmentKey {
    static let defaultValue: PathPush? = nil
}

extension EnvironmentValues {
    var pathPush: PathPush? {
        get { self[PathPushKey.self] }
        set { self[PathPushKey.self] = newValue }
    }
}

/// NavigationStack(path:) with its pages from `destination`. On iPadOS 15 a NavigationView
/// with one hidden link per page in the path, so changing the path pushes and pops as before.
struct PathStack<R: Hashable, Root: View, Destination: View>: View {
    @Binding var path: [R]
    let destination: (R) -> Destination
    let root: Root

    init(path: Binding<[R]>, @ViewBuilder destination: @escaping (R) -> Destination, @ViewBuilder root: () -> Root) {
        _path = path
        self.destination = destination
        self.root = root()
    }

    var body: some View {
        WithPerceptionTracking {
            if #available(iOS 16, *) {
                NavigationStack(path: $path) {
                    // The stack builds each page later, outside the caller's tracking.
                root.navigationDestination(for: R.self) { route in
                    WithPerceptionTracking { destination(route) }
                }
                }
            } else {
                NavigationView {
                    PathLevel(path: $path, index: 0, destination: { AnyView(destination($0)) }, content: AnyView(root))
                }
                .navigationViewStyle(.stack)
                .environment(\.pathPush, PathPush { value in
                    if let r = value as? R { path.append(r) }
                })
            }
        }
    }
}

/// One page of a PathStack on iPadOS 15, and the hidden link to the page after it.
private struct PathLevel<R: Hashable>: View {
    @Binding var path: [R]
    let index: Int
    let destination: (R) -> AnyView
    let content: AnyView

    var body: some View {
        WithPerceptionTracking {
            content.background(
                NavigationLink(
                    isActive: Binding(
                        get: { path.count > index },
                        set: { active in
                            if !active, path.count > index { path = Array(path.prefix(index)) }
                        }
                    ),
                    destination: { next },
                    label: { EmptyView() }
                )
                .hidden()
            )
        }
    }

    @ViewBuilder private var next: some View {
        if path.count > index {
            PathLevel(path: $path, index: index + 1, destination: destination, content: destination(path[index]))
        }
    }
}

/// NavigationLink(value:); on iPadOS 15 a row that pushes the value onto the PathStack around it.
struct PathLink<V: Hashable, Label: View>: View {
    let value: V
    let label: Label
    @Environment(\.pathPush) private var push

    init(value: V, @ViewBuilder label: () -> Label) {
        self.value = value
        self.label = label()
    }

    // No tracking wrapper: this reads no app state, and a builder here picks iOS 26 overloads.
    var body: some View {
        if #available(iOS 16, *) {
            NavigationLink(value: value) { label }
        } else {
            Button { push?.push(value) } label: {
                HStack {
                    label
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundColor(Color(uiColor: .tertiaryLabel))
                }
                .contentShape(Rectangle())
            }
            .foregroundColor(.primary)
        }
    }
}

/// NavigationStack with no path, as in sheets; a stacked NavigationView on iPadOS 15.
struct PlainStack<Content: View>: View {
    let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        WithPerceptionTracking {
            if #available(iOS 16, *) {
                NavigationStack { content }
            } else {
                NavigationView { content }.navigationViewStyle(.stack)
            }
        }
    }
}

// MARK: Small features

extension View {
    @ViewBuilder func compatScrollClipDisabled() -> some View {
        if #available(iOS 17, *) { scrollClipDisabled() } else { self }
    }

    @ViewBuilder func compatPresentationBackground(_ color: Color) -> some View {
        if #available(iOS 16.4, *) { presentationBackground(color) } else { self }
    }

    /// A sheet the size of a page on iPad, as Settings is.
    @ViewBuilder func compatPageSized() -> some View {
        if #available(iOS 18, *) { presentationSizing(.page) } else { self }
    }

    /// Half height first, then full; on iPadOS 15 sheets are a fixed size.
    @ViewBuilder func compatMediumAndLarge() -> some View {
        if #available(iOS 16, *) { presentationDetents([.medium, .large]) } else { self }
    }

    @ViewBuilder func compatLargeOnly() -> some View {
        if #available(iOS 16, *) { presentationDetents([.large]) } else { self }
    }

    @ViewBuilder func compatDismissKeyboardOnScroll() -> some View {
        if #available(iOS 16, *) { scrollDismissesKeyboard(.immediately) } else { self }
    }

    @ViewBuilder func compatTracking(_ amount: CGFloat) -> some View {
        if #available(iOS 16, *) { tracking(amount) } else { self }
    }

    /// Forms are grouped already on iPadOS 15.
    @ViewBuilder func compatGroupedForm() -> some View {
        if #available(iOS 16, *) { formStyle(.grouped) } else { self }
    }

    /// Two lines, with room kept for both so nothing moves when the text arrives.
    @ViewBuilder func compatTwoLines() -> some View {
        if #available(iOS 16, *) {
            lineLimit(2, reservesSpace: true)
        } else {
            lineLimit(2).frame(minHeight: 40, alignment: .topLeading)
        }
    }

    @ViewBuilder func compatHiddenScrollBackground() -> some View {
        if #available(iOS 16, *) { scrollContentBackground(.hidden) } else { self }
    }

    @ViewBuilder func compatHiddenBarBackground() -> some View {
        if #available(iOS 16, *) { toolbarBackground(.hidden, for: .navigationBar) } else { self }
    }

    @ViewBuilder func compatBounceBasedOnSize() -> some View {
        if #available(iOS 16.4, *) { scrollBounceBehavior(.basedOnSize) } else { self }
    }

    /// onChange with the new value only, which is all the app uses.
    @ViewBuilder func compatOnChange<V: Equatable>(of value: V, perform: @escaping (V) -> Void) -> some View {
        if #available(iOS 17, *) {
            onChange(of: value) { _, new in perform(new) }
        } else {
            onChange(of: value, perform: perform)
        }
    }

    /// onGeometryChange; on iPadOS 15 a GeometryReader behind the view reports the same value.
    @ViewBuilder func compatOnGeometryChange<T: Equatable>(_ of: @escaping (GeometryProxy) -> T, action: @escaping (T) -> Void) -> some View {
        if #available(iOS 16, *) {
            onGeometryChange(for: T.self, of: of, action: action)
        } else {
            background(
                GeometryReader { geo in
                    WithPerceptionTracking {
                        Color.clear
                            .onAppear { action(of(geo)) }
                            .onChange(of: of(geo)) { action($0) }
                    }
                }
            )
        }
    }
}

extension View {
    /// One toolbar item with no glass of its own behind it on iOS 26 and later, where it brings
    /// its own; the plain item before. ToolbarContent can't choose by version before iOS 16.
    @ViewBuilder func bareToolbarItem<V: View>(_ placement: ToolbarItemPlacement, @ViewBuilder _ content: () -> V) -> some View {
        let item = content()
        if #available(iOS 26, *) {
            toolbar { ToolbarItem(placement: placement) { item }.sharedBackgroundVisibility(.hidden) }
        } else {
            toolbar { ToolbarItem(placement: placement) { item } }
        }
    }
}

extension View {
    /// The top of a sheet that edits something, as iOS has it: a cross to leave it and a tick to keep it. Their names before iOS 26.
    func sheetBar(done: String, ready: Bool, cancel: @escaping () -> Void, finish: @escaping () -> Void) -> some View {
        toolbar {
            ToolbarItem(placement: .cancellationAction) {
                if #available(iOS 26, *) {
                    Button(role: .cancel, action: cancel) { Image(systemName: "xmark").foregroundStyle(Palette.text) }
                        .accessibilityLabel("Cancel")
                } else {
                    Button("Cancel", action: cancel)
                }
            }
            ToolbarItem(placement: .confirmationAction) {
                if #available(iOS 26, *) {
                    Button(action: finish) { Image(systemName: "checkmark").foregroundStyle(ready ? Palette.onAccent : Palette.muted) }
                        .buttonStyle(.glassProminent).tint(Palette.accent)
                        .disabled(!ready).accessibilityLabel(done)
                } else {
                    Button(done, action: finish).disabled(!ready)
                }
            }
        }
    }

    /// A menu whose label is drawn as it is. The default style gets a grey shape behind it when Button Shapes is on
    /// in the device's settings. iPadOS 15 has only the default.
    @ViewBuilder func plainMenu() -> some View {
        if #available(iOS 16, *) {
            menuStyle(.button).buttonStyle(PressStyle())
        } else {
            self
        }
    }
}

extension ToolbarItemPlacement {
    static var compatTrailing: ToolbarItemPlacement {
        if #available(iOS 17, *) { .topBarTrailing } else { .navigationBarTrailing }
    }

    static var compatLeading: ToolbarItemPlacement {
        if #available(iOS 17, *) { .topBarLeading } else { .navigationBarLeading }
    }
}

/// Task.sleep(for:) needs iOS 16.
func sleep(seconds: Double) async throws {
    try await Task.sleep(nanoseconds: UInt64(max(0, seconds) * 1_000_000_000))
}

/// LabeledContent("Name", value: "…"); on iPadOS 15 the same two texts on one row.
struct InfoRow: View {
    let title: String
    let value: String

    init(_ title: String, value: String) {
        self.title = title
        self.value = value
    }

    var body: some View {
        WithPerceptionTracking {
            if #available(iOS 16, *) {
                LabeledContent(title, value: value)
            } else {
                RowOfTwo(label: Text(title), content: Text(value).multilineTextAlignment(.trailing))
            }
        }
    }
}

/// LabeledContent { value } label: { name }; on iPadOS 15 the two on one row.
struct Labeled<Content: View, Label: View>: View {
    let content: Content
    let label: Label

    init(@ViewBuilder content: () -> Content, @ViewBuilder label: () -> Label) {
        self.content = content()
        self.label = label()
    }

    var body: some View {
        WithPerceptionTracking {
            if #available(iOS 16, *) {
                LabeledContent { content } label: { label }
            } else {
                RowOfTwo(label: label, content: content)
            }
        }
    }
}

/// A name on the left and its value on the right, as LabeledContent lays them out. Its own view,
/// because a builder inside the else of `if #available` picks overloads for the newest system.
private struct RowOfTwo<L: View, C: View>: View {
    let label: L
    let content: C

    var body: some View {
        WithPerceptionTracking {
            HStack {
                label
                Spacer(minLength: 12)
                content.foregroundColor(.secondary)
            }
        }
    }
}
