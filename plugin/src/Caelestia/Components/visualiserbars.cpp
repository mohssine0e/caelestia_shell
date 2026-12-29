#include "visualiserbars.hpp"

#include <qbrush.h>
#include <qpainter.h>
#include <qpainterpath.h>
#include <qpen.h>

#include <algorithm>
#include <cmath>

namespace caelestia::shell::components {

VisualiserBars::VisualiserBars(QQuickItem* parent)
    : QQuickPaintedItem(parent) {
    setAntialiasing(true);
}

void VisualiserBars::advance(qreal dt) {
    if (m_displayValues.isEmpty() || m_settled)
        return;

    // dt is in seconds (from FrameAnimation.frameTime), convert to ms
    const qreal dtMs = dt * 1000.0;
    const qreal tau = m_animationDuration / 3.0;
    const qreal alpha = tau > 0 ? 1.0 - std::exp(-dtMs / tau) : 1.0;

    bool allSettled = true;

    for (qsizetype i = 0; i < m_displayValues.size(); ++i) {
        const double diff = m_targetValues[i] - m_displayValues[i];

        if (std::abs(diff) > 0.001) {
            m_displayValues[i] += diff * alpha;
            allSettled = false;
        } else {
            m_displayValues[i] = m_targetValues[i];
        }
    }

    update();

    if (allSettled && !m_settled) {
        m_settled = true;
        emit settledChanged();
    }
}

void VisualiserBars::paint(QPainter* painter) {
    if (m_displayValues.isEmpty())
        return;

    painter->setRenderHint(QPainter::Antialiasing, true);
    painter->setPen(Qt::NoPen);

    drawSide(painter, false);
    drawSide(painter, true);
}

void VisualiserBars::drawSide(QPainter* painter, bool rightSide) {
    const qreal w = width();
    const qreal h = height();
    const auto count = m_displayValues.size();

    if (count == 0)
        return;

    // Keep the lyric gap clear while extending bars to both screen edges.
    const qreal sideWidth = w * (1.0 - m_centerGap) / 2.0;
    const qreal barWidth = std::min<qreal>(3.0, sideWidth);
    const qreal barSpacing = std::max<qreal>(0.0, m_spacing);

    if (barWidth <= 0)
        return;

    const qsizetype barCount = std::max<qsizetype>(1, static_cast<qsizetype>(std::floor((sideWidth + barSpacing) / (barWidth + barSpacing))));
    const qreal slotWidth = barCount > 1 ? (sideWidth - barWidth) / static_cast<qreal>(barCount - 1) : 0;
    const qreal sideOffset = rightSide ? w - sideWidth : 0;
    const qreal maxBarHeight = h;

    for (qsizetype i = 0; i < barCount; ++i) {
        // Interpolate the Cava samples instead of stretching a small set of bars apart.
        const qreal fraction = barCount > 1 ? static_cast<qreal>(i) / static_cast<qreal>(barCount - 1) : 0;
        const qreal sample = (rightSide ? fraction : 1.0 - fraction) * static_cast<qreal>(count - 1);
        const auto first = static_cast<qsizetype>(std::floor(sample));
        const auto second = std::min(first + 1, count - 1);
        const qreal blend = sample - static_cast<qreal>(first);
        const qreal value = std::clamp(m_displayValues[first] * (1.0 - blend) + m_displayValues[second] * blend, 0.0, 1.0);
        const qreal barHeight = value * maxBarHeight;

        if (barHeight <= 0)
            continue;

        const qreal x = static_cast<qreal>(i) * slotWidth + sideOffset;
        const qreal y = h - barHeight;
        const qreal r = std::min({ m_rounding, barWidth / 2.0, barHeight });

        QLinearGradient gradient(0, y, 0, h);
        gradient.setColorAt(0, m_primaryColor);
        gradient.setColorAt(1, m_secondaryColor);
        painter->setBrush(gradient);

        QPainterPath path;
        path.moveTo(x, h);
        path.lineTo(x, y + r);

        if (r > 0) {
            path.arcTo(x, y, r * 2, r * 2, 180, -90);
            path.lineTo(x + barWidth - r, y);
            path.arcTo(x + barWidth - r * 2, y, r * 2, r * 2, 90, -90);
        } else {
            path.lineTo(x, y);
            path.lineTo(x + barWidth, y);
        }

        path.lineTo(x + barWidth, h);
        path.closeSubpath();

        painter->drawPath(path);
    }
}

QVector<double> VisualiserBars::values() const {
    return m_values;
}

void VisualiserBars::setValues(const QVector<double>& values) {
    if (values == m_values)
        return;
    m_values = values;
    updateTargets();
    emit valuesChanged();
}

void VisualiserBars::setCompression(qreal value) {
    value = std::max(0.0, value);
    if (m_compression == value)
        return;
    m_compression = value;
    updateTargets();
    emit compressionChanged();
}

void VisualiserBars::updateTargets() {
    // Reuse the same storage for each sample batch. Compress before interpolation.
    m_targetValues.resize(m_values.size());
    for (qsizetype i = 0; i < m_values.size(); ++i) {
        const double value = std::max(0.0, m_values.at(i));
        m_targetValues[i] = value / (1.0 + value * m_compression);
    }
    m_displayValues.resize(m_values.size(), 0.0);
    const bool settled = m_values.isEmpty();
    if (settled)
        update();
    if (settled != m_settled) {
        m_settled = settled;
        emit settledChanged();
    }
}

bool VisualiserBars::settled() const {
    return m_settled;
}

QColor VisualiserBars::primaryColor() const {
    return m_primaryColor;
}

void VisualiserBars::setPrimaryColor(const QColor& color) {
    if (m_primaryColor == color)
        return;

    m_primaryColor = color;
    emit primaryColorChanged();
    update();
}

QColor VisualiserBars::secondaryColor() const {
    return m_secondaryColor;
}

void VisualiserBars::setSecondaryColor(const QColor& color) {
    if (m_secondaryColor == color)
        return;

    m_secondaryColor = color;
    emit secondaryColorChanged();
    update();
}

qreal VisualiserBars::rounding() const {
    return m_rounding;
}

void VisualiserBars::setRounding(qreal rounding) {
    if (qFuzzyCompare(m_rounding + 1.0, rounding + 1.0))
        return;

    m_rounding = rounding;
    emit roundingChanged();
    update();
}

qreal VisualiserBars::spacing() const {
    return m_spacing;
}

void VisualiserBars::setSpacing(qreal spacing) {
    if (qFuzzyCompare(m_spacing + 1.0, spacing + 1.0))
        return;

    m_spacing = spacing;
    emit spacingChanged();
    update();
}

qreal VisualiserBars::centerGap() const {
    return m_centerGap;
}

void VisualiserBars::setCenterGap(qreal centerGap) {
    if (qFuzzyCompare(m_centerGap + 1.0, centerGap + 1.0))
        return;

    m_centerGap = centerGap;
    emit centerGapChanged();
    update();
}

int VisualiserBars::animationDuration() const {
    return m_animationDuration;
}

void VisualiserBars::setAnimationDuration(int duration) {
    if (m_animationDuration == duration)
        return;

    m_animationDuration = duration;
    emit animationDurationChanged();
}

} // namespace caelestia::shell::components
