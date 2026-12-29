#pragma once

#include <qlist.h>
#include <qobject.h>
#include <qqmlintegration.h>

namespace caelestia::shell::components {

// Driven by the overlay's frame callback. There is no background timer.
class LyricsClock : public QObject {
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(qreal position READ position NOTIFY positionChanged)
    Q_PROPERTY(int lineIndex READ lineIndex NOTIFY lineIndexChanged)
    Q_PROPERTY(qreal cursor READ cursor NOTIFY cursorChanged)

public:
    explicit LyricsClock(QObject* parent = nullptr) : QObject(parent) {}

    [[nodiscard]] qreal position() const { return m_position; }
    [[nodiscard]] int lineIndex() const { return m_index; }
    [[nodiscard]] qreal cursor() const { return m_cursor; }

    Q_INVOKABLE void reset(const QList<double>& times, qreal position, qreal shift);
    Q_INVOKABLE void seek(qreal position, qreal shift);
    Q_INVOKABLE void advance(qreal sampled, qreal elapsed, qreal rate);

signals:
    void positionChanged();
    void lineIndexChanged();
    void cursorChanged();

private:
    [[nodiscard]] qreal scrollPhase(int index, qreal time) const;
    QList<double> m_times;
    qreal m_position = 0;
    qreal m_shift = 0;
    int m_index = -1;
    qreal m_cursor = -1;
};

} // namespace caelestia::shell::components
