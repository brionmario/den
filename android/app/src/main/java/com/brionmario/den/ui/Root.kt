package com.brionmario.den.ui

import androidx.activity.compose.BackHandler
import androidx.activity.compose.LocalActivity
import androidx.compose.animation.ExitTransition
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.foundation.background
import androidx.compose.foundation.focusGroup
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.saveable.rememberSaveableStateHolder
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusProperties
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.LifecycleEventEffect
import androidx.lifecycle.repeatOnLifecycle
import androidx.navigation.compose.NavHost
import androidx.navigation.compose.composable
import androidx.navigation.compose.currentBackStackEntryAsState
import androidx.navigation.compose.rememberNavController
import androidx.tv.material3.Icon
import androidx.tv.material3.IconButton
import androidx.tv.material3.IconButtonDefaults
import androidx.tv.material3.Tab
import androidx.tv.material3.TabDefaults
import androidx.tv.material3.TabRow
import androidx.tv.material3.TabRowDefaults
import androidx.tv.material3.Text
import coil3.SingletonImageLoader
import coil3.request.ImageRequest
import com.brionmario.den.DenApp
import com.brionmario.den.drawings.DenLogo
import com.brionmario.den.R
import com.brionmario.den.data.ResumeLink
import com.brionmario.den.data.knownTitle
import com.brionmario.den.data.resumePoint
import com.brionmario.den.model.Category
import com.brionmario.den.model.Filters
import com.brionmario.den.model.Kind
import com.brionmario.den.model.PlayTarget
import com.brionmario.den.model.TitleDetail
import com.brionmario.den.model.TitleRef
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.launch

private enum class TopTab(val label: String) { Home("Home"), Movies("Movies"), Shows("Shows"), Library("Watchlist"), Settings("Settings") }

private val tabs = TopTab.entries

private const val PAGE_FADE_MS = 150
private val LOGO_WIDTH = 47.dp

/** The app, for the profile in use; with more than one, it first asks who is watching. */
@Composable
fun DenRoot(
    app: DenApp,
    link: MutableStateFlow<ResumeLink?>,
    /** Den came back after Android ended it: Home starts on Continue watching, on what was being watched. */
    focusContinue: Boolean = false,
) {
    val profiles by app.profiles.state.collectAsState()
    val address = app.folder.state.collectAsState().value.address?.id
    val waiting = app.requests.state.collectAsState().value.waiting.map { it.ref.id }
    val notice by app.asks.notice.collectAsState()
    // When one of these changes the computer is asked, or told, again at once.
    WhileShown(profiles.currentId, address, waiting, notice?.asked?.id, notice == null) { app.asks.follow() }
    WhileShown(profiles.currentId, address) { app.viewers.followAccount() }
    LifecycleEventEffect(Lifecycle.Event.ON_STOP) { app.viewers.leave() }
    // A home screen's link is about the profile in use, so nobody is asked who is watching.
    val pending by link.collectAsState()
    LaunchedEffect(pending) { if (pending != null) app.viewers.choosing.value = false }
    // Someone was picked, so the page under it has to be given focus.
    var picked by remember { mutableStateOf(false) }
    if (app.viewers.choosing.collectAsState().value) {
        SideEffect { picked = true }
        WhoScreen(app)
    } else key(profiles.currentId) {
        // Another profile starts afresh: its own pages, places and lists.
        Pages(app, link, focusContinue && !picked, takeFocus = picked) { picked = true }
    }
}

/** Runs [work] while the app is on screen, and afresh when one of [keys] changes. */
@Composable
private fun WhileShown(vararg keys: Any?, work: suspend () -> Unit) {
    val owner = LocalLifecycleOwner.current
    LaunchedEffect(owner, *keys) { owner.repeatOnLifecycle(Lifecycle.State.STARTED) { work() } }
}

@Composable
private fun Pages(
    app: DenApp,
    link: MutableStateFlow<ResumeLink?>,
    focusContinue: Boolean,
    /** Focus starts on Home's tab, as "Who's watching?" had it. */
    takeFocus: Boolean,
    /** Another profile was picked from here. */
    onPick: () -> Unit,
) {
    val nav = rememberNavController()
    var continueFocus by remember { mutableStateOf(focusContinue) }
    var tab by rememberSaveable { mutableIntStateOf(0) }
    // A tab chosen from elsewhere (e.g. "Open Settings"); focus moves to it, since a
    // focused tab selects itself and the tab row would otherwise restore Home.
    var pendingTab by rememberSaveable { mutableStateOf<Int?>(null) }
    val tabFocus = remember { tabs.map { FocusRequester() } }
    val profileFocus = remember { FocusRequester() }
    // "Who's watching?" was opened from the top bar: Back from it lands on its button.
    var fromWho by remember { mutableStateOf(false) }
    LaunchedEffect(Unit) {
        if (!takeFocus) return@LaunchedEffect
        withFrameNanos { }
        runCatching { tabFocus[tab].requestFocus() }
    }
    // Each tab keeps its own scroll position and state while you move between tabs.
    val tabState = rememberSaveableStateHolder()
    // A press opens one page: a second one that lands while that page is still coming in
    // would put the same page on the stack twice, so it is dropped.
    val settled = { nav.currentBackStackEntry?.lifecycle?.currentState == Lifecycle.State.RESUMED }
    val openTitle: (TitleRef) -> Unit = { if (settled()) nav.navigate(Routes.detail(Handoff.title(it))) }
    val openResume: (TitleRef) -> Unit = { if (settled()) nav.navigate(Routes.resume(Handoff.title(it))) }
    val asks = rememberCoroutineScope()
    // What isn't in the folder, with nothing else to play it from, goes on the computer's request list.
    val ask: (PlayTarget) -> Boolean = { target -> app.folder.asksInstead.also { if (it) asks.launch { app.asks.ask(target.title) } } }
    val openSources: (PlayTarget) -> Unit = {
        if (settled()) {
            val play = folderRoute(app, it)
            if (play != null) nav.navigate(play) else if (!ask(it)) nav.navigate(Routes.sources(Handoff.target(it)))
        }
    }
    val chooseSource: (PlayTarget) -> Unit = {
        if (settled()) {
            val key = Handoff.target(it)
            Handoff.choose = key
            nav.navigate(Routes.sources(key))
        }
    }
    val openCategory: (Category, Kind?) -> Unit = { c, kind -> if (settled()) nav.navigate(Routes.category(Handoff.category(c), kind)) }

    // A poster that keeps focus starts loading its title and backdrop, so opening it is quick.
    val context = LocalContext.current
    val warm: (TitleDetail) -> Unit = remember(context) {
        { d -> d.background?.let { SingletonImageLoader.get(context).enqueue(ImageRequest.Builder(context).data(it).build()) } }
    }
    val prefetch: (TitleRef) -> Unit = remember(app) { { ref -> app.catalog.prefetch(ref, warm) } }
    // A Continue watching card opens the Resume screen, which needs only the season you are in.
    val prefetchResume: (TitleRef) -> Unit = remember(app) {
        { ref ->
            val at = app.library.state.value.resumePoint(ref.id)
            app.catalog.prefetchAround(ref, at?.season, at?.episode, warm)
        }
    }

    CompositionLocalProvider(LocalPrefetch provides prefetch) {
    // The default is a 700 ms cross-fade, which draws both whole screens each frame and runs at
    // about 18 fps on a TV. A short fade-in of the new screen alone keeps moving between them quick.
    NavHost(
        nav,
        startDestination = Routes.HOME,
        enterTransition = { fadeIn(tween(PAGE_FADE_MS)) },
        exitTransition = { ExitTransition.None },
        popEnterTransition = { fadeIn(tween(PAGE_FADE_MS)) },
        popExitTransition = { ExitTransition.None },
    ) {
        composable(Routes.HOME) {
            var barFocused by remember { mutableStateOf(false) }
            var confirmExit by remember { mutableStateOf(false) }
            // The current tab's list, so Back can scroll it to the top.
            var tabList by remember { mutableStateOf<LazyListState?>(null) }
            val scope = rememberCoroutineScope()
            val activity = LocalActivity.current

            LaunchedEffect(Unit) {
                if (!fromWho) return@LaunchedEffect
                withFrameNanos { }
                runCatching { profileFocus.requestFocus() }
                fromWho = false
            }

            // Back in a tab goes to the top bar; Back in the top bar asks before leaving.
            BackHandler {
                if (barFocused) {
                    confirmExit = true
                } else {
                    tabList?.let { scope.launch { it.scrollToItem(0) } }
                    runCatching { tabFocus[tab].requestFocus() }
                }
            }
            if (confirmExit) {
                ExitDialog(onExit = { activity?.finish() }, onStay = { confirmExit = false })
            }

            val hero = remember { HeroState() }
            if (tabs[tab] == TopTab.Home) HeroBackdrop(hero, tabList)
            Column(Modifier.fillMaxSize()) {
                Row(
                    Modifier
                        .padding(start = 48.dp, top = 20.dp, end = 48.dp, bottom = 8.dp)
                        .onFocusChanged { barFocused = it.hasFocus }
                        // Coming up from the content lands on the tab you were on, not the nearest item.
                        .focusProperties { onEnter = { (if (fromWho) profileFocus else tabFocus[tab]).requestFocus() } }
                        .focusGroup(),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    // The same room on both sides, so the pages are in the middle.
                    Box(Modifier.weight(1f)) { DenLogo(LOGO_WIDTH, Palette.colors) }
                    TabRow(
                        selectedTabIndex = tab,
                        // Dark enough to read over any picture behind it.
                        modifier = Modifier.background(Palette.surface.copy(alpha = 0.9f), CircleShape).padding(4.dp),
                        // The focused tab takes the same white fill as every other focused control.
                        indicator = { positions, rowFocused ->
                            positions.getOrNull(tab)?.let {
                                TabRowDefaults.PillIndicator(
                                    currentTabPosition = it,
                                    doesTabRowHaveFocus = rowFocused,
                                    activeColor = Palette.focus,
                                    inactiveColor = Color.White.copy(alpha = 0.19f),
                                )
                            }
                        },
                    ) {
                        tabs.forEachIndexed { index, t ->
                            Tab(
                                selected = tab == index,
                                onFocus = { if (pendingTab == null) tab = index },
                                modifier = Modifier.focusRequester(tabFocus[index]),
                                colors = TabDefaults.pillIndicatorTabColors(
                                    // Readable over a picture while focus is further down.
                                    inactiveContentColor = Palette.text.copy(alpha = 0.7f),
                                    focusedContentColor = Palette.onFocus,
                                ),
                            ) {
                                Text(t.label, modifier = Modifier.padding(horizontal = 16.dp, vertical = 6.dp))
                            }
                        }
                    }
                    Row(Modifier.weight(1f), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp, Alignment.End)) {
                        IconButton(
                            onClick = { if (settled()) nav.navigate(Routes.SEARCH) },
                            colors = IconButtonDefaults.colors(focusedContainerColor = Palette.focus, focusedContentColor = Palette.onFocus),
                        ) {
                            Icon(painterResource(R.drawable.ic_search), contentDescription = "Search")
                        }
                        BellButton(app, openTitle)
                        ProfileButton(app, Modifier.focusRequester(profileFocus)) { if (settled()) { fromWho = true; nav.navigate(Routes.WHO) } }
                    }
                }
                LaunchedEffect(pendingTab) {
                    val want = pendingTab ?: return@LaunchedEffect
                    tab = want
                    runCatching { tabFocus[want].requestFocus() }
                    pendingTab = null
                }
                tabState.SaveableStateProvider(tab) {
                    val list = rememberLazyListState()
                    SideEffect { tabList = list }
                    // The poster this tab opened last. Only the rows drawn on coming back look
                    // for it, so a row scrolled to later never pulls focus.
                    val back = rememberSaveable(saver = BackTarget.Saver) { BackTarget() }
                    LaunchedEffect(back) {
                        withFrameNanos { }
                        back.clear()
                    }
                    CompositionLocalProvider(LocalBackTarget provides back) {
                        when (tabs[tab]) {
                            TopTab.Home -> HomeScreen(app, openTitle, openResume, prefetchResume, openCategory, list, hero, openSources, focusContinue = continueFocus, onContinueFocused = { continueFocus = false })
                            TopTab.Shows -> BrowseScreen(app, Kind.Series, openTitle, list)
                            TopTab.Movies -> BrowseScreen(app, Kind.Movie, openTitle, list)
                            TopTab.Library -> LibraryScreen(app, openTitle, onBrowse = { pendingTab = TopTab.Home.ordinal }, list)
                            TopTab.Settings -> SettingsScreen(app, list)
                        }
                    }
                }
            }
        }
        composable(Routes.WHO) { WhoScreen(app, onPick = { onPick(); nav.popBackStack() }) }
        composable(Routes.SEARCH) { SearchScreen(app, openTitle, openCategory) }
        composable(Routes.CATEGORY) { entry ->
            val category = entry.arguments?.getString("key")?.let(Handoff::category)
            val kind = entry.arguments?.getString("kind")?.let { k -> Kind.entries.firstOrNull { it.name == k } }
            if (category == null) Message("This page has expired.", action = "Back", onAction = { nav.popBackStack() }, takeFocus = true)
            else Filters.of(category)?.let { FindScreen(app, it, kind, openTitle) } ?: CategoryScreen(app, category, kind, openTitle)
        }
        composable(Routes.DETAIL) { entry ->
            val ref = entry.arguments?.getString("key")?.let(Handoff::title)
            if (ref == null) Message("This page has expired.", action = "Back", onAction = { nav.popBackStack() }, takeFocus = true)
            else DetailScreen(app, ref, onPlay = openSources, onChoose = chooseSource, onOpenTitle = openTitle)
        }
        composable(Routes.RESUME) { entry ->
            val ref = entry.arguments?.getString("key")?.let(Handoff::title)
            if (ref == null) Message("This page has expired.", action = "Back", onAction = { nav.popBackStack() }, takeFocus = true)
            else ResumeScreen(
                app,
                ref,
                onPlay = { target, fromStart ->
                    if (nav.shows(entry)) {
                        val play = folderRoute(app, target, fromStart)
                        if (play != null || !ask(target)) nav.navigate(play ?: Handoff.target(target).let { key ->
                            if (fromStart) Handoff.fromStart = key
                            Routes.sources(key)
                        })
                    }
                },
                // In place of the Resume screen, so Back never comes round to it again.
                onTitle = {
                    if (nav.shows(entry)) {
                        nav.navigate(Routes.detail(Handoff.title(ref))) {
                            popUpTo(Routes.RESUME) { inclusive = true }
                        }
                    }
                },
            )
        }
        composable(Routes.SOURCES) { entry ->
            val key = entry.arguments?.getString("key")
            val target = key?.let(Handoff::target)
            val auto = remember(key) { key != null && Handoff.autoPlay == key }
            if (auto) Handoff.autoPlay = null
            val fromStart = remember(key) { key != null && Handoff.fromStart == key }
            if (fromStart) Handoff.fromStart = null
            val switched = remember(key) { Handoff.switched?.takeIf { it.key == key } }
            if (switched != null) Handoff.switched = null
            val choose = remember(key) { key != null && Handoff.choose == key }
            if (choose) Handoff.choose = null
            if (target == null) Message("This page has expired.", action = "Back", onAction = { nav.popBackStack() }, takeFocus = true)
            else SourcesScreen(
                app,
                target,
                autoPlay = auto,
                listOnly = switched != null || choose,
                switched = switched,
                onPlay = { picked ->
                    val request = if (fromStart) {
                        PlayRequest(
                            picked.target, picked.url, picked.stream, picked.fileName, fromStart = true,
                            fallbacks = picked.fallbacks, triedBefore = picked.triedBefore, failed = picked.failed,
                        )
                    } else {
                        picked
                    }
                    // Only from the sources page itself: once the player has taken its place,
                    // another start would put a second player over the first.
                    if (nav.shows(entry)) {
                        nav.navigate(Routes.player(Handoff.play(request))) {
                            popUpTo(Routes.SOURCES) { inclusive = true }
                        }
                    }
                },
                onBack = { nav.popBackStack() },
            )
        }
        composable(Routes.PLAYER) { entry ->
            val key = entry.arguments?.getString("key")
            // Held for this screen's life: the link is dropped on exit, and the screen must
            // not redraw as "expired" while it closes.
            val request = remember(key) { key?.let(Handoff::play) }
            // Leaving the player for the title's page: the one under it when Play was pressed
            // there, else in place of the Resume screen (or on top of whatever was under it).
            // The player is left once: a second press that lands while it goes would act on
            // the page that takes its place.
            val toTitle: (TitleRef) -> Unit = { title ->
                if (nav.shows(entry)) {
                    key?.let(Handoff::dropPlay)
                    nav.popBackStack()
                    val below = nav.currentBackStackEntry?.destination?.route
                    if (below != Routes.DETAIL) {
                        if (below == Routes.RESUME) nav.popBackStack()
                        nav.navigate(Routes.detail(Handoff.title(title)))
                    }
                }
            }
            // The player is left for another screen: the Resume screen under it gives way
            // to the title page first, so Back from there never comes round to it again.
            val leaveFor: (title: TitleRef, route: String) -> Unit = { title, route ->
                if (nav.shows(entry)) {
                    key?.let(Handoff::dropPlay)
                    nav.popBackStack()
                    if (nav.currentBackStackEntry?.destination?.route == Routes.RESUME) {
                        nav.popBackStack()
                        nav.navigate(Routes.detail(Handoff.title(title)))
                    }
                    nav.navigate(route)
                }
            }
            if (request == null) Message("This video link has expired.", action = "Back", onAction = { nav.popBackStack() }, takeFocus = true)
            else PlayerScreen(
                app,
                request,
                // Back lands on the title's page: the Resume screen under the player would
                // only repeat the player's own panel.
                onExit = {
                    if (nav.previousBackStackEntry?.destination?.route == Routes.RESUME) {
                        toTitle(request.target.title)
                    } else if (nav.shows(entry)) {
                        key?.let(Handoff::dropPlay)
                        nav.popBackStack()
                    }
                },
                // The list in place of the player; the source picked there resumes where this one was.
                onSources = { stream, failed, failedKeys ->
                    if (nav.shows(entry)) {
                        val target = Handoff.target(request.target)
                        Handoff.switched = Switched(target, streamKey(stream), failed, failedKeys)
                        leaveFor(request.target.title, Routes.sources(target))
                    }
                },
                onNext = { next, auto ->
                    if (nav.shows(entry)) {
                        leaveFor(next.title, folderRoute(app, next) ?: Handoff.target(next).let { key ->
                            if (auto) Handoff.autoPlay = key
                            Routes.sources(key)
                        })
                    }
                },
                onTitle = { toTitle(request.target.title) },
            )
        }
    }

    // A popup about a request, never over the video.
    val notice by app.asks.notice.collectAsState()
    val here = nav.currentBackStackEntryAsState().value?.destination?.route
    LaunchedEffect(here) { app.asks.playing = here == Routes.PLAYER }
    notice?.takeIf { here != Routes.PLAYER }?.let { NoticeDialog(app, it) { title -> nav.navigate(Routes.detail(Handoff.title(title))) } }

    DisposableEffect(Unit) { onDispose { app.asks.playing = false } }

    // A private account was closed: the pages open may be about something that is hidden now. A video plays on, and
    // the profile being edited stays, with only the tabs under it.
    val closings by app.viewers.closings.collectAsState()
    var closed by remember { mutableIntStateOf(closings) }
    LaunchedEffect(closings, here) {
        if (closed == closings || here == Routes.PLAYER) return@LaunchedEffect
        closed = closings
        if (here != Routes.WHO) nav.popBackStack(Routes.HOME, inclusive = false)
    }

    // A resume link from a home screen: the Resume screen, then its sources, which start
    // the release played last on their own (or stay up to pick one) and resume where it was.
    // Back from the player lands on the title's page in place of the Resume screen.
    val pending by link.collectAsState()
    LaunchedEffect(pending) {
        val open = pending ?: return@LaunchedEffect
        link.value = null
        val title = app.library.state.value.knownTitle(open.id) ?: return@LaunchedEffect
        nav.popBackStack(Routes.HOME, inclusive = false)
        nav.navigate(Routes.resume(Handoff.title(title)))
        val target = PlayTarget(title, open.season, open.episode)
        nav.navigate(folderRoute(app, target) ?: Handoff.target(target).let { key ->
            Handoff.autoPlay = key
            Routes.sources(key)
        })
    }
    }
}

/** Asks before leaving the app. "Keep watching" has focus, so a stray OK doesn't exit. */
@Composable
private fun ExitDialog(onExit: () -> Unit, onStay: () -> Unit) = ConfirmDialog(
    icon = R.drawable.ic_logout,
    title = "Leave Den?",
    body = "Your place in anything you were watching is saved.",
    first = "Keep watching",
    onFirst = onStay,
    second = "Exit",
    onSecond = onExit,
    onDismiss = onStay,
)

/** Whether [entry]'s page is the one showing: a page on its way out, or under another, acts on nothing. */
private fun androidx.navigation.NavController.shows(entry: androidx.navigation.NavBackStackEntry): Boolean =
    currentBackStackEntry?.id == entry.id
