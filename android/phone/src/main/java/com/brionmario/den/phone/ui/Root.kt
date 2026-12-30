package com.brionmario.den.phone.ui

import androidx.activity.compose.LocalOnBackPressedDispatcherOwner
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.IconButton
import androidx.compose.material3.NavigationBar
import androidx.compose.material3.NavigationBarItem
import androidx.compose.material3.NavigationBarItemDefaults
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LifecycleEventEffect
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.repeatOnLifecycle
import androidx.navigation.NavHostController
import androidx.navigation.compose.NavHost
import androidx.navigation.compose.composable
import androidx.navigation.compose.currentBackStackEntryAsState
import androidx.navigation.compose.rememberNavController
import com.brionmario.den.data.episodeLabel
import com.brionmario.den.data.resumePoint
import com.brionmario.den.model.Category
import com.brionmario.den.model.Kind
import com.brionmario.den.model.PlayTarget
import com.brionmario.den.model.TitleRef
import com.brionmario.den.phone.PhoneApp
import com.brionmario.den.phone.R
import kotlinx.coroutines.launch

/** The bottom tabs, short nouns. */
private enum class Tab(val label: String, val icon: Int) {
    Home("Home", R.drawable.ic_home),
    Movies("Movies", R.drawable.ic_movie),
    Shows("Shows", R.drawable.ic_tv),
    MyDen("My Den", R.drawable.ic_sofa),
    Search("Search", R.drawable.ic_search),
}

/** The app, for the profile in use; with more than one, it first asks who is watching. */
@Composable
fun PhoneRoot(app: PhoneApp) {
    val profiles by app.profiles.state.collectAsState()
    val address = app.folder.state.collectAsState().value.address?.id
    val waiting = app.requests.state.collectAsState().value.waiting.map { it.key }
    val notice by app.asks.notice.collectAsState()
    // When one of these changes the computer is asked, or told, again at once.
    WhileShown(profiles.currentId, address, waiting, notice?.asked?.key, notice == null) { app.asks.follow() }
    WhileShown(profiles.currentId, address) { app.viewers.followAccount() }
    LifecycleEventEffect(Lifecycle.Event.ON_STOP) { app.viewers.leave() }
    // Another profile starts afresh: its own pages, places and lists.
    if (app.viewers.choosing.collectAsState().value) WhoScreen(app) else key(profiles.currentId) { Pages(app) }
}

/** Runs [work] while the app is on screen, and afresh when one of [keys] changes. */
@Composable
private fun WhileShown(vararg keys: Any?, work: suspend () -> Unit) {
    val owner = LocalLifecycleOwner.current
    LaunchedEffect(owner, *keys) { owner.repeatOnLifecycle(Lifecycle.State.STARTED) { work() } }
}

/** The tabs at the bottom; a title, its sources and the player open over them. */
@Composable
private fun Pages(app: PhoneApp) {
    val nav = rememberNavController()
    fun openTitle(ref: TitleRef) = nav.navigate(Routes.detail(Handoff.title(ref)))
    fun openCategory(c: Category, kind: Kind?) = nav.navigate(Routes.category(Handoff.category(c), kind))
    fun openSources(target: PlayTarget, fromStart: Boolean, from: String? = null, auto: Boolean = false, choose: Boolean = false) {
        // What is in the viewer's own folder plays from there, unless they ask for the list.
        app.folder.play(target)?.takeIf { !choose }?.let { play ->
            nav.navigate(Routes.player(Handoff.play(folderRequest(target, play, fromStart)))) { from?.let { popUpTo(it) { inclusive = true } } }
            return
        }
        // What isn't in the folder, with nothing else to play it from, goes on the computer's request list.
        if (!choose && from == null && app.folder.asksInstead) {
            app.asks.want(target)
            return
        }
        val key = Handoff.target(target)
        if (auto) Handoff.autoPlay = key
        if (choose) Handoff.choose = key
        nav.navigate(Routes.sources(key, fromStart)) { from?.let { popUpTo(it) { inclusive = true } } }
    }

    /** Straight to what plays when that is clear, else the title's page. */
    fun playTitle(ref: TitleRef) {
        val library = app.library.state.value
        val at = library.resumePoint(ref.id)
        if (playable(app, ref, library)) openSources(PlayTarget(ref, at?.season, at?.episode), fromStart = false) else openTitle(ref)
    }

    // A popup about a request, never over the video.
    val notice by app.asks.notice.collectAsState()
    val here = nav.currentBackStackEntryAsState().value?.destination?.route
    LaunchedEffect(here) { app.asks.playing = here == Routes.PLAYER }
    DisposableEffect(Unit) { onDispose { app.asks.playing = false } }
    notice?.takeIf { here != Routes.PLAYER }?.let { NoticeDialog(app, it, ::openTitle) { target -> openSources(target, fromStart = false) } }

    // A private account was closed: the pages open may be about something that is hidden now. A video plays on, and
    // the profile being edited stays, with only the tabs under it.
    val closings by app.viewers.closings.collectAsState()
    var closed by remember { mutableIntStateOf(closings) }
    LaunchedEffect(closings, here) {
        if (closed == closings || here == Routes.PLAYER) return@LaunchedEffect
        closed = closings
        if (here != Routes.PROFILE) nav.popBackStack(Routes.TABS, inclusive = false)
    }

    CompositionLocalProvider(LocalOpenSettings provides { page -> nav.navigate(Routes.settings(page)) }) {
        NavHost(nav, startDestination = Routes.TABS, modifier = Modifier.fillMaxSize().background(Palette.background)) {
            composable(Routes.TABS) {
                Tabs(
                    app, ::openTitle, ::playTitle, ::openCategory,
                    openLibrary = { history -> nav.navigate(Routes.library(history)) },
                    openProfile = { id -> nav.navigate(Routes.profile(id)) },
                    onSettings = { nav.navigate(Routes.SETTINGS) },
                )
            }
            composable(Routes.LIBRARY) { entry ->
                val history = entry.arguments?.getString("view") == "history"
                Page("Watchlist and history", onBack = { nav.popBackStack() }) { WatchlistScreen(app, history, ::openTitle) }
            }
            composable(Routes.PROFILE) { entry ->
                ProfileEditor(app, entry.arguments?.getString("id") ?: Routes.NEW_PROFILE, onDone = { nav.popBackStack() })
            }
            composable(Routes.SETTINGS) {
                SettingsScreen(app, onBack = { nav.popBackStack() })
            }
            composable(Routes.SETTINGS_PAGE) { entry ->
                SettingsScreen(app, onBack = { nav.popBackStack() }, startOn = entry.arguments?.getString("page"))
            }
            composable(Routes.DETAIL) { entry ->
                val ref = entry.arguments?.getString("key")?.let(Handoff::title)
                if (ref == null) {
                    Gone(nav)
                    return@composable
                }
                TitleScreen(
                    app,
                    ref,
                    onBack = { nav.popBackStack() },
                    onPlay = { target, fromStart -> openSources(target, fromStart) },
                    onChoose = { target -> openSources(target, fromStart = false, choose = true) },
                    onOpenTitle = ::openTitle,
                )
            }
            composable(Routes.SOURCES) { entry ->
                val key = entry.arguments?.getString("key")
                val target = key?.let(Handoff::target)
                if (key == null || target == null) {
                    Gone(nav)
                    return@composable
                }
                val fromStart = entry.arguments?.getString("start") == "start"
                // Read once: the countdown's start, and the source the player left.
                val auto = rememberSaveable { (Handoff.autoPlay == key).also { if (it) Handoff.autoPlay = null } }
                val choose = rememberSaveable { (Handoff.choose == key).also { if (it) Handoff.choose = null } }
                val switched = remember { Handoff.switched?.takeIf { it.key == key }?.also { Handoff.switched = null } }
                val heading = listOfNotNull(target.title.name, episodeLabel(target.season, target.episode)).joinToString(" · ")
                Page(heading, onBack = { nav.popBackStack() }) { SourcesScreen(
                    app,
                    target,
                    onPlay = { request ->
                        // The player takes the list's place; leaving it for other sources opens the list again.
                        nav.navigate(Routes.player(Handoff.play(request))) { popUpTo(Routes.SOURCES) { inclusive = true } }
                    },
                    onBack = { nav.popBackStack() },
                    autoPlay = auto,
                    fromStart = fromStart,
                    switched = switched,
                    choose = choose,
                ) }
            }
            composable(Routes.PLAYER) { entry ->
                val key = entry.arguments?.getString("key")
                val request = remember { key?.let(Handoff::play) }
                if (key == null || request == null) {
                    Gone(nav)
                    return@composable
                }
                DisposableEffect(key) { onDispose { if (nav.currentBackStackEntry?.id != entry.id) Handoff.dropPlay(key) } }
                PlayerScreen(
                    app,
                    request,
                    onExit = { nav.popBackStack() },
                    onNext = { next, auto -> openSources(next, fromStart = true, from = Routes.PLAYER, auto = auto) },
                    onSources = { stream, failed, failedKeys ->
                        val targetKey = Handoff.target(request.target)
                        Handoff.switched = Switched(targetKey, streamKey(stream), failed, failedKeys)
                        nav.navigate(Routes.sources(targetKey, request.fromStart)) { popUpTo(Routes.PLAYER) { inclusive = true } }
                    },
                    onTitle = {
                        val page = Handoff.title(request.target.title)
                        val under = nav.previousBackStackEntry
                        if (under?.destination?.route == Routes.DETAIL && under.arguments?.getString("key") == page) nav.popBackStack()
                        else nav.navigate(Routes.detail(page)) { popUpTo(Routes.PLAYER) { inclusive = true } }
                    },
                )
            }
            composable(Routes.CATEGORY) { entry ->
                val category = entry.arguments?.getString("key")?.let(Handoff::category)
                if (category == null) {
                    Gone(nav)
                    return@composable
                }
                val kind = entry.arguments?.getString("kind")?.let { k -> Kind.entries.firstOrNull { it.name == k } }
                Page(category.label, onBack = { nav.popBackStack() }) {
                    CategoryScreen(app, category, kind, ::openTitle)
                }
            }
        }
    }
}

/** Opens one settings page by name, such as "catalog", from anywhere under [PhoneRoot]. */
val LocalOpenSettings = staticCompositionLocalOf<(String) -> Unit> { {} }

/** A route whose objects are gone, as after Android closed the app in the background: back to where it was. */
@Composable
private fun Gone(nav: NavHostController) {
    LaunchedEffect(Unit) { if (!nav.popBackStack()) nav.navigate(Routes.TABS) }
}

/** A page over the tabs: a back arrow and its name. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun Page(title: String, onBack: () -> Unit, content: @Composable () -> Unit) {
    Column(Modifier.fillMaxSize().background(Palette.background)) {
        TopAppBar(
            title = { Text(title, maxLines = 1, overflow = TextOverflow.Ellipsis) },
            // The arrow goes through the system Back, so a page that handles Back itself handles both.
            navigationIcon = {
                val dispatcher = LocalOnBackPressedDispatcherOwner.current?.onBackPressedDispatcher
                IconButton(onClick = { dispatcher?.onBackPressed() ?: onBack() }) { AppIcon(R.drawable.ic_back, contentDescription = "Back") }
            },
            colors = TopAppBarDefaults.topAppBarColors(containerColor = Palette.background),
        )
        Box(Modifier.weight(1f)) { content() }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun Tabs(
    app: PhoneApp,
    open: (TitleRef) -> Unit,
    play: (TitleRef) -> Unit,
    openCategory: (Category, Kind?) -> Unit,
    openLibrary: (history: Boolean) -> Unit,
    openProfile: (String) -> Unit,
    onSettings: () -> Unit,
) {
    val profile = @Composable { Row { BellButton(app, open); ProfileButton(app, openProfile, onSettings) } }
    var tab by rememberSaveable { mutableStateOf(Tab.Home) }
    val homeList = rememberLazyListState()
    val movieList = rememberLazyListState()
    val showList = rememberLazyListState()
    Scaffold(
        containerColor = Palette.background,
        topBar = {
            if (tab != Tab.Search) {
                TopAppBar(
                    title = { if (tab == Tab.Home) DenLogo(52.dp) else Text(tab.label) },
                    actions = {
                        if (tab == Tab.MyDen) IconButton(onClick = onSettings) { AppIcon(R.drawable.ic_settings, contentDescription = "Settings") }
                        profile()
                    },
                    colors = TopAppBarDefaults.topAppBarColors(containerColor = Palette.background),
                )
            }
        },
        bottomBar = {
            NavigationBar(containerColor = Palette.surface) {
                Tab.entries.forEach { t ->
                    NavigationBarItem(
                        selected = t == tab,
                        onClick = { tab = t },
                        icon = { AppIcon(t.icon, contentDescription = null) },
                        label = { Text(t.label) },
                        colors = NavigationBarItemDefaults.colors(
                            selectedIconColor = Palette.text,
                            selectedTextColor = Palette.text,
                            indicatorColor = Palette.tonal,
                            unselectedIconColor = Palette.muted,
                            unselectedTextColor = Palette.muted,
                        ),
                    )
                }
            }
        },
        contentWindowInsets = WindowInsets(0),
    ) { padding ->
        Box(Modifier.padding(padding).fillMaxSize()) {
            when (tab) {
                Tab.Home -> HomeScreen(app, open, play, openCategory, homeList)
                Tab.Movies -> BrowseScreen(app, Kind.Movie, open, movieList)
                Tab.Shows -> BrowseScreen(app, Kind.Series, open, showList)
                Tab.MyDen -> MyDenScreen(app, open, play, openLibrary, onBrowse = { tab = Tab.Movies })
                Tab.Search -> Box(Modifier.fillMaxSize().statusBarsPadding()) { SearchScreen(app, open, play, openCategory, profile) }
            }
        }
    }
}
