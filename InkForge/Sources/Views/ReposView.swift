import SwiftUI

struct ReposView: View {
    @ObservedObject var workspace: WorkspaceStore
    @EnvironmentObject private var app: AppModel
    var onboarding: () -> Void

    @State private var showWizard = false
    @State private var showSettings = false
    @State private var showBuilds = false

    var body: some View {
        NavigationStack {
            ZStack {
                PaperBackground()
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        topCard
                        quickActions
                        if !workspace.recentRepoObjects.isEmpty && workspace.repoFilter.isEmpty {
                            recentSection
                        }
                        allReposSection
                        if workspace.repos.isEmpty && app.isSignedIn {
                            EmptyStateView(symbol: "tray", title: "还没有仓库",
                                           message: "在 GitHub 上新建一个空仓库，或用「新建工程」直接建库并推送模板。",
                                           actionTitle: "新建工程") { showWizard = true }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 30)
                }
                .refreshable {
                    if app.isSignedIn {
                        await app.verifyToken()
                        await workspace.loadRepositories(force: true)
                    }
                    workspace.drafts = LocalStore.listDrafts()
                }
            }
            .navigationTitle("墨码")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        showSettings = true
                    } label: {
                        Image(systemName: "gearshape")
                            .foregroundColor(Ink.inkSoft)
                    }
                }
            }
            .sheet(isPresented: $showWizard) {
                NewProjectWizard(workspace: workspace)
                    .environmentObject(app)
            }
            .sheet(isPresented: $showSettings) {
                SettingsView(app: app, build: app.build, showsDone: true)
                    .environmentObject(app)
            }
            .sheet(isPresented: $showBuilds) {
                BuildView(build: app.build, workspace: workspace)
                    .environmentObject(app)
            }
        }
        .task {
            if app.isSignedIn {
                await workspace.loadRepositories()
            }
            workspace.drafts = LocalStore.listDrafts()
        }
    }

    // MARK: - 顶部

    private var topCard: some View {
        ZStack(alignment: .bottomTrailing) {
            InkCard(padding: 18, cornerRadius: 20) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        Text("墨码")
                            .font(Ink.serif(26, .semibold))
                            .foregroundColor(Ink.ink)
                        Text("InkForge")
                            .font(Ink.mono(11))
                            .foregroundColor(Ink.inkFaint)
                            .padding(.top, 6)
                        Spacer()
                    }
                    Text(app.isSignedIn ? "在手机上改代码，云端出 IPA。" : "没连 GitHub 也能先逛内置示例。")
                        .font(Ink.sans(12))
                        .foregroundColor(Ink.inkSoft)

                    HStack(spacing: 14) {
                        if let user = app.user {
                            HStack(spacing: 5) {
                                Image(systemName: "person.crop.circle")
                                    .font(.system(size: 12))
                                Text(user.login)
                                    .font(Ink.sans(11))
                            }
                            .foregroundColor(Ink.inkFaint)
                        }
                        if app.isSignedIn {
                            HStack(spacing: 4) {
                                Circle()
                                    .fill(app.hasWorkflowScope ? Ink.jade : Ink.gold)
                                    .frame(width: 5, height: 5)
                                Text(app.hasWorkflowScope ? "workflow 权限正常" : "缺少 workflow 权限")
                                    .font(Ink.sans(11))
                                    .foregroundColor(Ink.inkFaint)
                            }
                        }
                        Text("\(workspace.repos.count) 个仓库")
                            .font(Ink.sans(11))
                            .foregroundColor(Ink.inkFaint)
                    }
                }
            }
            Text("墨")
                .font(Ink.serif(54, .bold))
                .foregroundColor(Ink.seal.opacity(0.08))
                .padding(.trailing, 14)
                .padding(.bottom, 4)
        }
    }

    private var quickActions: some View {
        HStack(spacing: 10) {
            NavigationLink {
                DraftsView(workspace: workspace)
            } label: {
                QuickActionTile(symbol: "folder.badge.gearshape", title: "本地草稿",
                                subtitle: "\(workspace.drafts.count) 个")
            }
            .buttonStyle(InkPlainButtonStyle())

            Button {
                showWizard = true
            } label: {
                QuickActionTile(symbol: "plus.square.dashed", title: "新建工程",
                                subtitle: "建库 + 模板")
            }
            .buttonStyle(InkPlainButtonStyle())

            Button {
                showBuilds = true
            } label: {
                QuickActionTile(symbol: "shippingbox", title: "IPA 仓库",
                                subtitle: "\(app.build.localIPAs.count) 个")
            }
            .buttonStyle(InkPlainButtonStyle())
        }
    }

    // MARK: - 仓库

    private var recentSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            InkSectionHeader(title: "最近打开")
            ForEach(workspace.recentRepoObjects.prefix(3)) { repo in
                NavigationLink {
                    BrowserView(workspace: workspace, repo: repo)
                } label: {
                    RepoRow(repo: repo, highlight: false)
                }
                .buttonStyle(InkPlainButtonStyle())
            }
        }
    }

    private var allReposSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            InkSectionHeader(title: "我的仓库", subtitle: app.isSignedIn ? "公开与私有仓库都会列出" : nil)
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 13))
                    .foregroundColor(Ink.inkFaint)
                TextField("搜仓库名、语言或描述", text: $workspace.repoFilter)
                    .font(Ink.sans(13))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                if !workspace.repoFilter.isEmpty {
                    Button {
                        workspace.repoFilter = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundColor(Ink.inkFaint)
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(RoundedRectangle(cornerRadius: 12).fill(Ink.card.opacity(0.85)))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Ink.line.opacity(0.7), lineWidth: 0.8))

            if !app.isSignedIn {
                notSignedInCard
            } else if workspace.filteredRepos.isEmpty {
                if workspace.busy == nil {
                    Text(workspace.repoFilter.isEmpty ? "正在加载…" : "没有匹配的仓库")
                        .font(Ink.sans(12))
                        .foregroundColor(Ink.inkFaint)
                        .padding(.vertical, 12)
                }
            } else {
                ForEach(workspace.filteredRepos) { repo in
                    NavigationLink {
                        BrowserView(workspace: workspace, repo: repo)
                    } label: {
                        RepoRow(repo: repo, highlight: false)
                    }
                    .buttonStyle(InkPlainButtonStyle())
                }
            }

            if let busy = workspace.busy {
                BusyBanner(text: busy)
            }
            if let error = workspace.errorText {
                Text(error)
                    .font(Ink.sans(11))
                    .foregroundColor(Ink.seal)
            }
        }
    }

    private var notSignedInCard: some View {
        InkCard(padding: 16, cornerRadius: 18) {
            VStack(alignment: .leading, spacing: 10) {
                Text("还没有连接 GitHub")
                    .font(Ink.sans(14, .semibold))
                    .foregroundColor(Ink.ink)
                Text("连接后可以拉取全部仓库、改代码、触发云端编译。也可以先去本地草稿箱体验编辑器。")
                    .font(Ink.sans(12))
                    .foregroundColor(Ink.inkSoft)
                    .lineSpacing(2)
                HStack(spacing: 10) {
                    Button("连接 GitHub", action: onboarding)
                        .buttonStyle(SealButtonStyle(compact: true))
                    NavigationLink {
                        DraftsView(workspace: workspace)
                    } label: {
                        Text("打开本地草稿")
                    }
                    .buttonStyle(InkButtonStyle(compact: true))
                }
            }
        }
    }
}

struct QuickActionTile: View {
    let symbol: String
    let title: String
    let subtitle: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 17))
                .foregroundColor(Ink.seal)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(Ink.sans(13, .medium))
                    .foregroundColor(Ink.ink)
                Text(subtitle)
                    .font(Ink.sans(10))
                    .foregroundColor(Ink.inkFaint)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Ink.card.opacity(0.9))
                .overlay(RoundedRectangle(cornerRadius: 16).stroke(Ink.line.opacity(0.7), lineWidth: 0.8))
        )
    }
}

struct RepoRow: View {
    let repo: GHRepo
    var highlight: Bool = false

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 9)
                    .fill(Ink.seal.opacity(0.08))
                    .frame(width: 32, height: 32)
                Image(systemName: repo.isPrivate ? "lock" : "book.closed")
                    .font(.system(size: 13))
                    .foregroundColor(repo.isPrivate ? Ink.gold : Ink.seal)
            }
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(repo.name)
                        .font(Ink.sans(14, .medium))
                        .foregroundColor(Ink.ink)
                        .lineLimit(1)
                    if repo.isPrivate {
                        StatusPill(text: "私有", color: Ink.gold)
                    }
                    if repo.fork {
                        StatusPill(text: "Fork", color: Ink.inkFaint)
                    }
                    if repo.archived {
                        StatusPill(text: "归档", color: Ink.inkFaint)
                    }
                }
                if let description = repo.description, !description.isEmpty {
                    Text(description)
                        .font(Ink.sans(11))
                        .foregroundColor(Ink.inkSoft)
                        .lineLimit(2)
                }
                HStack(spacing: 8) {
                    if let language = repo.language {
                        Text(language)
                            .font(Ink.sans(10))
                            .foregroundColor(Ink.inkFaint)
                    }
                    Text("更新于 \(DateText.relative(repo.pushedAt ?? repo.updatedAt))")
                        .font(Ink.sans(10))
                        .foregroundColor(Ink.inkFaint)
                    if let stars = repo.stargazersCount, stars > 0 {
                        HStack(spacing: 2) {
                            Image(systemName: "star.fill").font(.system(size: 8))
                            Text("\(stars)").font(Ink.sans(10))
                        }
                        .foregroundColor(Ink.inkFaint)
                    }
                }
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.system(size: 10, weight: .semibold))
                .foregroundColor(Ink.inkFaint.opacity(0.7))
                .padding(.top, 10)
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(highlight ? Ink.seal.opacity(0.06) : Ink.card.opacity(0.82))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(Ink.line.opacity(0.55), lineWidth: 0.7))
        )
    }
}
