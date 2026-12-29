#include "lyricsclock.hpp"

#include <algorithm>
#include <cmath>

namespace caelestia::shell::components {

void LyricsClock::reset(const QList<double>& times, qreal position, qreal shift) {
    m_times = times;
    seek(position, shift);
}

void LyricsClock::advance(qreal sampled, qreal elapsed, qreal rate) {
    // Match advanceClock in lyrics.js. Smooth jitter without moving backwards,
    // but follow a seek or a resumed player immediately.
    if (elapsed > 0 && elapsed < 0.25) {
        const qreal predicted = m_position + elapsed * rate;
        const qreal error = sampled - predicted;
        if (std::abs(error) <= 0.25)
            sampled = std::max(m_position, predicted + error * std::min(1.0, elapsed * 6));
    }
    seek(sampled, m_shift);
}

void LyricsClock::seek(qreal position, qreal shift) {
    if (!std::isfinite(position) || !std::isfinite(shift))
        return;

    const qreal time = position + shift;
    const auto next = std::upper_bound(m_times.cbegin(), m_times.cend(), time);
    const int index = static_cast<int>(next - m_times.cbegin()) - 1;
    const qreal cursor = scrollPhase(index, time);
    const bool moved = m_position != position;
    const bool changedLine = m_index != index;
    const bool scrolling = m_cursor != cursor;
    m_position = position;
    m_shift = shift;
    m_index = index;
    m_cursor = cursor;

    if (moved)
        emit positionChanged();
    if (changedLine)
        emit lineIndexChanged();
    if (scrolling)
        emit cursorChanged();
}

qreal LyricsClock::scrollPhase(int index, qreal time) const {
    if (m_times.isEmpty())
        return -1;

    // Animate around the nearest boundary. The asymmetric windows leave a
    // stable reading interval even when lines are closer than 900 ms.
    const int next = index + 1;
    const int boundary = index < 0 || (next < m_times.size() && m_times[next] - time < time - m_times[index])
        ? next : index;
    const qreal at = m_times[boundary];
    if (boundary == 0 && at <= 0)
        return 0;
    const qreal before = boundary > 0 ? std::min(0.5, (at - m_times[boundary - 1]) * 0.45) : std::min(0.5, at);
    const qreal after = boundary + 1 < m_times.size() ? std::min(0.4, (m_times[boundary + 1] - at) * 0.4) : 0.4;
    if (time < at - before)
        return boundary - 1;
    if (time >= at + after)
        return boundary;
    return boundary - 1 + (time - at + before) / (before + after);
}

} // namespace caelestia::shell::components
