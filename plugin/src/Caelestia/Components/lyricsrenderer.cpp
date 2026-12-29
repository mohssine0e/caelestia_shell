#include "lyricsrenderer.hpp"

#include <qeasingcurve.h>
#include <qglyphrun.h>
#include <qpainter.h>
#include <qquickwindow.h>
#include <qsggeometry.h>
#include <qsgmaterial.h>
#include <qsgmaterialshader.h>
#include <qsgnode.h>
#include <qsgtexture.h>
#include <qtextboundaryfinder.h>
#include <qtextlayout.h>

#include <algorithm>
#include <cmath>
#include <cstring>
#include <map>
#include <memory>
#include <numbers>
#include <utility>

namespace caelestia::shell::components {
namespace {

using namespace Qt::StringLiterals;

constexpr int density = 2;
constexpr int padding = 10;
constexpr int maxAtlas = 4096;

struct Vertex {
    float x, y;
    float u, v;
    float left, top, right, bottom;
    float edge, slope, light, radius;
};

const QSGGeometry::AttributeSet& attributes() {
    static const QSGGeometry::Attribute attrs[] = {
        QSGGeometry::Attribute::create(0, 2, QSGGeometry::FloatType, true),
        QSGGeometry::Attribute::create(1, 2, QSGGeometry::FloatType),
        QSGGeometry::Attribute::create(2, 4, QSGGeometry::FloatType),
        QSGGeometry::Attribute::create(3, 4, QSGGeometry::FloatType),
    };
    static const QSGGeometry::AttributeSet set{4, sizeof(Vertex), attrs};
    return set;
}

class LyricsMaterial;

class LyricsShader final : public QSGMaterialShader {
public:
    LyricsShader() {
        setShaderFileName(VertexStage, u":/shaders/lyrics.vert.qsb"_s);
        setShaderFileName(FragmentStage, u":/shaders/lyrics.frag.qsb"_s);
    }

    bool updateUniformData(RenderState& state, QSGMaterial* material, QSGMaterial*) override;

    void updateSampledImage(RenderState&, int, QSGTexture**, QSGMaterial*, QSGMaterial*) override;
};

class LyricsMaterial final : public QSGMaterial {
public:
    std::unique_ptr<QSGTexture> atlas;
    qint64 key = 0;
    QColor accent;
    QColor base;

    QSGMaterialType* type() const override {
        static QSGMaterialType type;
        return &type;
    }
    QSGMaterialShader* createShader(QSGRendererInterface::RenderMode) const override {
        return new LyricsShader;
    }
    int compare(const QSGMaterial* other) const override {
        const auto otherKey = static_cast<const LyricsMaterial*>(other)->key;
        return key == otherKey ? 0 : key < otherKey ? -1 : 1;
    }
};

bool LyricsShader::updateUniformData(RenderState& state, QSGMaterial* material, QSGMaterial*) {
    auto* data = state.uniformData()->data();
    if (state.isMatrixDirty())
        std::memcpy(data, state.combinedMatrix().constData(), 64);
    if (state.isOpacityDirty()) {
        const float opacity = state.opacity();
        std::memcpy(data + 64, &opacity, sizeof(opacity));
    }
    // std140 aligns each vec4 to 16 bytes. Store premultiplied colors so
    // changing the palette never requires rasterizing the glyph atlas again.
    const auto* mat = static_cast<const LyricsMaterial*>(material);
    const auto writeColor = [data](int offset, const QColor& color) {
        const float a = color.alphaF();
        const float rgba[] = {color.redF() * a, color.greenF() * a, color.blueF() * a, a};
        std::memcpy(data + offset, rgba, sizeof(rgba));
    };
    writeColor(80, mat->accent);
    writeColor(96, mat->base);
    return true;
}

void LyricsShader::updateSampledImage(RenderState& state, int binding, QSGTexture** texture,
                                     QSGMaterial* material, QSGMaterial*) {
    if (binding != 1)
        return;
    *texture = static_cast<LyricsMaterial*>(material)->atlas.get();
    (*texture)->commitTextureOperations(state.rhi(), state.resourceUpdateBatch());
}

// Font engines stay on the GUI thread. Pack each shaped grapheme into an
// isolated cell, leaving room for the shader to sample the surrounding halo.
struct Glyph {
    QRawFont font;
    quint32 id;
    QPointF baseline;
};

struct Tile {
    QList<Glyph> glyphs;
    QRectF ink;
    QRect cell;
};

bool canWave(const QString& text) {
    // Never separate cursive runs or syllables in complex scripts.
    return std::all_of(text.cbegin(), text.cend(), [](QChar ch) {
        return ch.script() == QChar::Script_Latin || ch.script() == QChar::Script_Cyrillic ||
               ch.script() == QChar::Script_Greek || ch.script() == QChar::Script_Common ||
               ch.script() == QChar::Script_Inherited;
    });
}

qreal ease(qreal x) {
    static const QEasingCurve curve = [] {
        QEasingCurve c(QEasingCurve::BezierSpline);
        c.addCubicBezierSegment({0.25, 0.1}, {0.25, 1.0}, {1.0, 1.0});
        return c;
    }();
    return curve.valueForProgress(std::clamp(x, 0.0, 1.0));
}

} // namespace

LyricsRenderer::LyricsRenderer(QQuickItem* parent) : QQuickItem(parent) {
    setFlag(ItemHasContents);
}

void LyricsRenderer::setWords(const QVariantList& words) {
    if (words == m_words)
        return;
    m_words = words;
    polish();
    emit wordsChanged();
}

void LyricsRenderer::setAccentColor(const QColor& color) {
    if (m_accentColor == color)
        return;
    m_accentColor = color;
    update();
    emit accentColorChanged();
}

void LyricsRenderer::setBaseColor(const QColor& color) {
    if (m_baseColor == color)
        return;
    m_baseColor = color;
    update();
    emit baseColorChanged();
}

void LyricsRenderer::setPixelSize(int pixels) {
    pixels = std::clamp(pixels, 12, 72);
    if (m_pixelSize == pixels)
        return;
    m_pixelSize = pixels;
    polish();
    emit pixelSizeChanged();
}

void LyricsRenderer::setLineEnd(qreal seconds) {
    if (!std::isfinite(seconds))
        seconds = -1;
    if (m_lineEnd == seconds)
        return;
    m_lineEnd = seconds;
    polish();
    emit lineEndChanged();
}

void LyricsRenderer::setPlayhead(qreal seconds) {
    if (m_playhead == seconds || !std::isfinite(seconds))
        return;
    const qreal previous = m_playhead;
    m_playhead = seconds;
    emit playheadChanged();
    if (m_layout.isEmpty() || std::max(previous, seconds) < m_layout.first().start ||
        std::min(previous, seconds) > m_settledAt)
        return;
    update();
}

void LyricsRenderer::geometryChange(const QRectF& geometry, const QRectF& oldGeometry) {
    QQuickItem::geometryChange(geometry, oldGeometry);
    if (geometry.width() != oldGeometry.width())
        polish();
}

void LyricsRenderer::updatePolish() {
    const bool wasReady = ready();
    m_atlas = {};
    m_layout.clear();
    m_clusterCount = 0;
    m_settledAt = 0;
    if (width() > 0 && !m_words.isEmpty())
        layoutLine();
    if (wasReady != ready())
        emit readyChanged();
    update();
}

void LyricsRenderer::layoutLine() {
    QString text;
    QList<qsizetype> starts;
    QList<bool> split;
    for (const auto& value : std::as_const(m_words)) {
        const auto data = value.toMap();
        const auto part = data.value(u"text"_s).toString();
        bool ok = false;
        const auto start = data.value(u"time"_s).toDouble(&ok);
        if (!ok || !std::isfinite(start) || part.isEmpty())
            return;
        if (!text.isEmpty())
            text += u' ';
        starts.append(text.size());
        split.append(canWave(part));
        text += part;
        const auto end = data.value(u"end"_s).toDouble();
        m_layout.append(Word{start, end - start, part.isRightToLeft(), {}, {}});
    }

    QFont font(QStringList{u"Inter"_s, u"IBM Plex Sans Arabic"_s, u"Noto Sans"_s});
    font.setWeight(QFont::Bold);
    font.setPixelSize(m_pixelSize);
    font.setHintingPreference(QFont::PreferNoHinting);
    font.setStyleStrategy(QFont::NoSubpixelAntialias);
    QTextLayout layout(text, font);
    QTextOption format;
    format.setAlignment(Qt::AlignHCenter);
    format.setWrapMode(QTextOption::WordWrap);
    layout.setTextOption(format);
    qreal height = 0;
    layout.beginLayout();
    for (;;) {
        auto line = layout.createLine();
        if (!line.isValid())
            break;
        line.setLineWidth(width());
        line.setPosition(QPointF(0, height));
        height += std::max(line.height(), m_pixelSize * 1.33);
    }
    layout.endLayout();

    // String indexes are logical, while the returned glyph positions already
    // incorporate bidi, kerning, ligatures, line breaks and font fallback.
    QList<std::map<qsizetype, Tile>> groups(m_layout.size());
    QTextBoundaryFinder boundaries(QTextBoundaryFinder::Grapheme, text);
    const auto runs = layout.glyphRuns(0, text.size(), QTextLayout::RetrieveAll);
    for (const auto& run : runs) {
        const auto ids = run.glyphIndexes();
        const auto positions = run.positions();
        const auto indices = run.stringIndexes();
        if (indices.size() != ids.size() || positions.size() != ids.size())
            return;
        const auto raw = run.rawFont();
        for (qsizetype i = 0; i < ids.size(); ++i) {
            const auto offset = indices[i];
            if (offset < 0 || offset >= text.size() || text.at(offset).isSpace())
                continue;
            const auto wi = std::upper_bound(starts.cbegin(), starts.cend(), offset) - starts.cbegin() - 1;
            boundaries.setPosition(offset);
            const auto cluster = boundaries.isAtBoundary() ? offset : boundaries.toPreviousBoundary();
            auto& tile = groups[wi][split[wi] ? cluster : starts[wi]];
            tile.glyphs.append(Glyph{raw, ids[i], positions[i]});
            tile.ink |= raw.boundingRect(ids[i]).translated(positions[i]);
        }
    }

    int x = 0, y = 0, rowHeight = 0, usedWidth = 0;
    for (qsizetype i = 0; i < groups.size(); ++i) {
        auto& word = m_layout[i];
        if (!(word.duration > 0) || !std::isfinite(word.duration)) {
            const auto end = i + 1 < groups.size() ? m_layout[i + 1].start : m_lineEnd;
            word.duration = end > word.start ? std::clamp(end - word.start, 0.08, 2.5) : 0.35;
        }
        m_settledAt = std::max(m_settledAt, word.start + std::max(1.2, word.duration * 1.6));
        auto& group = groups[i];
        for (auto& [offset, tile] : group) {
            if (tile.ink.isEmpty())
                continue;
            const auto size = tile.ink.toAlignedRect().size() + QSize(2 * padding, 2 * padding);
            if (size.width() * density > maxAtlas)
                return;
            if (x + size.width() > std::max(1024, size.width())) {
                x = 0;
                y += rowHeight;
                rowHeight = 0;
            }
            if ((y + size.height()) * density > maxAtlas)
                return;
            tile.cell = QRect(QPoint(x, y), size);
            x += size.width();
            rowHeight = std::max(rowHeight, size.height());
            usedWidth = std::max(usedWidth, x);
            word.bounds |= tile.ink;
            word.clusters.append(Cluster{tile.ink, QRectF(tile.cell), int(word.clusters.size()), 0});
            ++m_clusterCount;
        }
        if (word.clusters.isEmpty())
            return;
        for (auto& cluster : word.clusters)
            cluster.count = split[i] ? int(word.clusters.size()) : 0;
    }
    if (m_lineEnd >= 0)
        m_settledAt = m_lineEnd + 0.5;

    m_atlas = QImage(usedWidth * density, (y + rowHeight) * density, QImage::Format_ARGB32_Premultiplied);
    if (m_atlas.isNull())
        return;
    m_atlas.fill(Qt::transparent);
    QPainter painter(&m_atlas);
    painter.scale(density, density);
    painter.setRenderHint(QPainter::TextAntialiasing);
    painter.setPen(Qt::white);
    for (const auto& group : std::as_const(groups)) {
        for (const auto& [offset, tile] : group) {
            if (tile.cell.isEmpty())
                continue;
            const auto origin = tile.cell.topLeft() + QPoint(padding, padding) - tile.ink.toAlignedRect().topLeft();
            for (const auto& glyph : tile.glyphs) {
                QGlyphRun run;
                run.setRawFont(glyph.font);
                run.setGlyphIndexes({glyph.id});
                run.setPositions({glyph.baseline});
                painter.drawGlyphRun(origin, run);
            }
        }
    }
    painter.end();
    setImplicitHeight(std::ceil(height));
}

QSGNode* LyricsRenderer::updatePaintNode(QSGNode* oldNode, UpdatePaintNodeData*) {
    auto* node = static_cast<QSGGeometryNode*>(oldNode);
    if (!ready() || width() <= 0 || !window()) {
        delete node;
        return nullptr;
    }

    if (!node) {
        node = new QSGGeometryNode;
        auto* geometry = new QSGGeometry(attributes(), 0);
        geometry->setDrawingMode(QSGGeometry::DrawTriangles);
        node->setGeometry(geometry);
        node->setFlag(QSGNode::OwnsGeometry);
        auto* material = new LyricsMaterial;
        material->setFlag(QSGMaterial::Blending);
        node->setMaterial(material);
        node->setFlag(QSGNode::OwnsMaterial);
    }

    auto* material = static_cast<LyricsMaterial*>(node->material());
    if (material->accent != m_accentColor || material->base != m_baseColor) {
        material->accent = m_accentColor;
        material->base = m_baseColor;
        node->markDirty(QSGNode::DirtyMaterial);
    }
    if (material->key != m_atlas.cacheKey()) {
        material->atlas.reset(window()->createTextureFromImage(m_atlas));
        if (!material->atlas) {
            delete node;
            return nullptr;
        }
        material->atlas->setFiltering(QSGTexture::Linear);
        material->key = m_atlas.cacheKey();
        node->markDirty(QSGNode::DirtyMaterial);
    }

    auto* geometry = node->geometry();
    if (geometry->vertexCount() != m_clusterCount * 6)
        geometry->allocate(m_clusterCount * 6);
    auto* vertex = static_cast<Vertex*>(geometry->vertexData());
    const qreal du = qreal(density) / m_atlas.width();
    const qreal dv = qreal(density) / m_atlas.height();
    const bool exiting = m_lineEnd >= 0 && m_playhead >= m_lineEnd;
    const qreal light = exiting ? 1.0 - ease((m_playhead - m_lineEnd) / 0.5) : 1.0;

    for (const auto& word : std::as_const(m_layout)) {
        const qreal elapsed = m_playhead - word.start;
        const qreal t = std::max(0.0, elapsed);
        const qreal sweep = exiting ? 1.4 : std::min(1.4, t / word.duration - 0.1);
        // Bring the accent in gradually for held notes. A 1.49 s word should
        // look almost the same as a 1.51 s word, including in cursive scripts.
        const qreal strength = std::clamp((word.duration - 0.65) / 0.85, 0.0, 1.0);
        const qreal hold = t < word.duration ? strength * std::sin(std::numbers::pi * t / word.duration) : 0;
        const qreal glow = std::max(0.55 * hold, 1.0 - ease(t / std::max(1.2, word.duration * 1.2)));
        const qreal radius = elapsed >= 0 && !exiting ? glow * density * 8.0 : 0;
        const qreal pulseTime = std::max(1.0, word.duration);
        const qreal pulse = elapsed > 0 && elapsed < pulseTime ? std::sin(ease(t / pulseTime) * std::numbers::pi) : 0;
        const qreal center = word.bounds.center().x();

        for (const auto& part : word.clusters) {
            const auto& cell = part.cell;
            const auto& ink = part.ink;
            const qreal x = std::floor(ink.left()) - padding;
            const qreal y = std::floor(ink.top()) - padding;
            const int count = std::max(1, part.count);
            const qreal direction = word.rtl ? -1.0 : 1.0;
            const qreal slope = direction / (count * std::max(ink.width(), 1.0));
            const qreal start = word.rtl ? ink.right() : ink.left();
            const qreal origin = qreal(part.index) / count;
            qreal lift = 0, scale = 1;
            if (part.count && elapsed >= 0) {
                // The crest follows the sweep across the word. Stretch the
                // rise for a sustained syllable rather than starting it late.
                const qreal crest = (origin + 1.0 / count + 0.1) * word.duration;
                const qreal rise = std::max(0.36, crest - origin * word.duration);
                const qreal up = std::clamp((t - crest + rise) / rise, 0.0, 1.0);
                const qreal down = std::clamp((t - crest) / (1.5 * rise), 0.0, 1.0);
                const qreal wave = up * up * (3 - 2 * up);
                const qreal settle = 1 - (1 - down) * (1 - down);
                lift = m_pixelSize * (0.05 * wave - 0.03 * settle);
                scale += 0.11 * strength * (wave - settle);
            } else if (!part.count) {
                // Transform the whole shaped run to preserve joined letters.
                lift = m_pixelSize * 0.05 * hold;
                scale += 0.04 * hold;
            }

            const auto put = [&](qreal dx, qreal dy) {
                const qreal lx = x + dx;
                const qreal ly = y + dy;
                const qreal px = center + (lx - center) * (1 + 0.025 * pulse)
                    + direction * pulse * 0.05 * m_pixelSize + (lx - ink.center().x()) * (scale - 1);
                const qreal py = ly - lift + (ly - ink.center().y()) * (scale - 1);
                *vertex++ = {float(px), float(py), float((cell.x() + dx) * du), float((cell.y() + dy) * dv),
                    float(cell.left() * du), float(cell.top() * dv), float(cell.right() * du), float(cell.bottom() * dv),
                    float(10 * (origin + (lx - start) * slope - sweep)), float(10 * slope / density),
                    float(elapsed < 0 ? 0.0 : light), float(radius)};
            };
            put(0, 0);
            put(cell.width(), 0);
            put(0, cell.height());
            put(0, cell.height());
            put(cell.width(), 0);
            put(cell.width(), cell.height());
        }
    }
    node->markDirty(QSGNode::DirtyGeometry);
    return node;
}

} // namespace caelestia::shell::components
