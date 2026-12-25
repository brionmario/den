package com.brionmario.den.ui

import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.focusGroup
import androidx.compose.foundation.gestures.BringIntoViewSpec
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusDirection
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusProperties
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.tv.material3.ButtonDefaults
import androidx.tv.material3.Icon
import androidx.tv.material3.MaterialTheme
import androidx.tv.material3.Text
import coil3.compose.AsyncImage
import com.brionmario.den.DenApp
import com.brionmario.den.R
import com.brionmario.den.data.continuePoint
import com.brionmario.den.data.resumePoint
import com.brionmario.den.model.Kind
import com.brionmario.den.model.PlayTarget
import com.brionmario.den.model.TitleDetail
import com.brionmario.den.model.TitleRef

/** Room for the title and its buttons, with the first row's name and the top of its posters still on the screen. */
val HERO_HEIGHT = 290.dp

/** What is known of the title Home shows large. The page fills it in; the picture is drawn behind the top bar too. */
class HeroState {
    private var id: String? = null
    var detail by mutableStateOf<TitleDetail?>(null)
        private set

    fun show(ref: TitleRef, known: TitleDetail?) {
        if (id == ref.id && known == null) return
        id = ref.id
        detail = known
    }
}

/**
 * The title's picture over the whole width, behind the top bar and Home's first rows. It goes up and fades as [list]
 * scrolls. Both are read while drawing, so scrolling only moves the layer and composes nothing.
 */
@Composable
fun HeroBackdrop(hero: HeroState, list: LazyListState?) {
    val picture = hero.detail?.background ?: return
    Box(
        Modifier.fillMaxWidth().fillMaxHeight(0.92f).graphicsLayer {
            // The picture and both fades are one texture, as on a title's page.
            compositingStrategy = CompositingStrategy.Offscreen
            val gone = when {
                list == null -> 0f
                list.firstVisibleItemIndex > 0 -> size.height
                else -> list.firstVisibleItemScrollOffset.toFloat()
            }
            translationY = -gone
            alpha = (1f - gone / (size.height * 0.6f)).coerceIn(0f, 1f)
        },
    ) {
        AsyncImage(model = picture, contentDescription = null, contentScale = ContentScale.Crop, alignment = Alignment.TopCenter, modifier = Modifier.fillMaxSize())
        Box(Modifier.fillMaxSize().background(Brush.horizontalGradient(0f to Palette.background.copy(alpha = 0.85f), 0.55f to Palette.background.copy(alpha = 0.25f), 1f to Color.Transparent)))
        Box(Modifier.fillMaxSize().background(Brush.verticalGradient(0.5f to Color.Transparent, 1f to Palette.background)))
    }
}

/** One title, large: what it is, Play, Watchlist and More info. Up and Down come in on Play. */
@Composable
fun Hero(app: DenApp, ref: TitleRef, inFolder: Boolean, hero: HeroState, onPlay: (PlayTarget) -> Unit, onOpen: (TitleRef) -> Unit, modifier: Modifier = Modifier) {
    LaunchedEffect(ref.id) {
        hero.show(ref, app.catalog.knownDetail(ref))
        try {
            app.catalog.detailUpdates(ref).collect { hero.show(ref, it) }
        } catch (e: kotlinx.coroutines.CancellationException) {
            throw e
        } catch (e: Exception) {
            // Its name and buttons are enough; its page says what went wrong.
        }
    }
    val d = hero.detail?.takeIf { it.ref.id == ref.id }
    val library by app.library.state.collectAsState()
    val saved = library.titles.any { it.title.id == ref.id }
    val play = remember { FocusRequester() }
    val target = LocalBackTarget.current
    val back = rememberBackFocus(HERO)
    if (back != null) LaunchedEffect(back) { focusBack(back) }
    Column(
        modifier.fillMaxWidth().height(HERO_HEIGHT).padding(horizontal = 48.dp).padding(bottom = 26.dp),
        verticalArrangement = Arrangement.spacedBy(8.dp, Alignment.Bottom),
    ) {
        Text(
            ref.name,
            style = MaterialTheme.typography.displayMedium.copy(fontSize = 50.sp, lineHeight = 52.sp, fontWeight = FontWeight.SemiBold),
            color = Palette.text,
            maxLines = 2,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.fillMaxWidth(0.6f),
        )
        Text(
            listOfNotNull(ref.year, d?.runtime?.takeIf { ref.kind == Kind.Movie }, d?.genres?.take(2)?.joinToString(", ")?.ifEmpty { null }).joinToString("  ·  "),
            style = MaterialTheme.typography.bodyMedium,
            color = Palette.muted,
            maxLines = 1,
        )
        d?.description?.let {
            Text(it, style = MaterialTheme.typography.bodyLarge, color = Palette.text, maxLines = 2, overflow = TextOverflow.Ellipsis, modifier = Modifier.fillMaxWidth(0.5f))
        }
        Row(
            horizontalArrangement = Arrangement.spacedBy(Spacing.buttons),
            verticalAlignment = Alignment.CenterVertically,
            modifier = Modifier
                .padding(top = 6.dp)
                .focusProperties {
                    onEnter = { if (requestedFocusDirection == FocusDirection.Down || requestedFocusDirection == FocusDirection.Up) runCatching { play.requestFocus() } }
                }
                .focusGroup(),
        ) {
            Button(
                onClick = {
                    val start = d?.let { startOf(it, continuePoint(it, library)) } ?: PlayTarget(ref).takeIf { ref.kind == Kind.Movie }
                    // Its page has the way on for one that can't be started from here.
                    if (start != null && (inFolder || start.title.imdbId != null)) {
                        target?.note(HERO, PLAY)
                        onPlay(start)
                    } else {
                        target?.note(HERO, INFO)
                        onOpen(ref)
                    }
                },
                modifier = Modifier.focusRequester(play).backFocus(back, PLAY),
                colors = ButtonDefaults.colors(
                    containerColor = Palette.accent,
                    contentColor = Palette.onAccent,
                    focusedContainerColor = Palette.focus,
                    focusedContentColor = Palette.onFocus,
                ),
            ) {
                Icon(painterResource(R.drawable.ic_play), contentDescription = null, modifier = Modifier.size(16.dp))
                Spacer(Modifier.width(8.dp))
                Text(if (library.resumePoint(ref.id) != null) "Resume" else "Play", fontWeight = FontWeight.SemiBold)
            }
            RoundAction(if (saved) R.drawable.ic_check else R.drawable.ic_add, if (saved) "In watchlist" else "Watchlist") { app.library.toggle(d?.ref ?: ref) }
            RoundAction(R.drawable.ic_info, "More info", Modifier.backFocus(back, INFO)) { target?.note(HERO, INFO); onOpen(ref) }
        }
    }
}

/**
 * Keeps Home at its top while focus is on the title shown large. Every other row scrolls as TVs do, with room for
 * its name ([above] a card) and for what is under a card ([below]).
 */
@OptIn(ExperimentalFoundationApi::class)
class HeroScroll(private val rows: BringIntoViewSpec, private val above: Float, private val below: Float) : BringIntoViewSpec {
    var onHero = false
    override fun calculateScrollDistance(offset: Float, size: Float, containerSize: Float): Float =
        if (onHero) 0f else rows.calculateScrollDistance(offset - above, size + above + below, containerSize)
}

/** Names for [BackTarget]. */
private const val HERO = "hero"
private const val PLAY = "play"
private const val INFO = "info"
