import SwiftUI

struct RootView: View {
    @EnvironmentObject private var app: AppModel
    @State private var tab: Int = 0
    @State private var showOnboarding = false

    var body: some View {
        ZStack(alignment: .bottom) {
            TabView(selection: $tab) {
                ReposView(workspace: app.workspace, onboarding: { showOnboarding = true })
                    .tabItem {
                        Label("代码", systemImage: "chevron.left.forwardslash.chevron.right")
                    }
                    .tag(0)

                AIView(chat: app.chat, workspace: app.workspace)
                    .tabItem {
                        Label("AI", systemImage: "sparkles")
                    }
                    .tag(1)

                BuildView(build: app.build, workspace: app.workspace)
                    .tabItem {
                        Label("编译", systemImage: "hammer")
                    }
                    .tag(2)
                    .badge(app.build.activeRuns.count)

                SettingsView(app: app, build: app.build)
                    .tabItem {
                        Label("设置", systemImage: "slider.horizontal.3")
                    }
                    .tag(3)
            }
            .tint(Ink.seal)

            if let toast = app.toast {
                ToastView(text: toast.text, isError: toast.isError)
                    .padding(.bottom, 64)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .onTapGesture { app.toast = nil }
            }
        }
        .onAppear {
            LocalStore.installSampleIfNeeded()
            app.workspace.drafts = LocalStore.listDrafts()
            app.build.reloadLocalIPAs()
            if !app.isSignedIn {
                showOnboarding = true
            }
        }
        .task {
            if app.isSignedIn, app.user == nil {
                await app.verifyToken()
                await app.workspace.loadRepositories()
            }
        }
        .sheet(isPresented: $showOnboarding) {
            OnboardingView()
                .environmentObject(app)
        }
    }
}
