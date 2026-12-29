#pragma once

#include <qimage.h>
#include <qqmlintegration.h>
#include <qquickitem.h>
#include <qvariant.h>

namespace caelestia::shell::components {

// One reusable, word-timed line. Only the geometry changes during playback.
class LyricsRenderer : public QQuickItem {
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(QVariantList words READ words WRITE setWords NOTIFY wordsChanged)
    Q_PROPERTY(qreal playhead READ playhead WRITE setPlayhead NOTIFY playheadChanged)
    Q_PROPERTY(qreal lineEnd READ lineEnd WRITE setLineEnd NOTIFY lineEndChanged)
    Q_PROPERTY(int pixelSize READ pixelSize WRITE setPixelSize NOTIFY pixelSizeChanged)
    Q_PROPERTY(bool ready READ ready NOTIFY readyChanged)

public:
    explicit LyricsRenderer(QQuickItem* parent = nullptr);

    [[nodiscard]] QVariantList words() const { return m_words; }
    [[nodiscard]] qreal playhead() const { return m_playhead; }
    [[nodiscard]] qreal lineEnd() const { return m_lineEnd; }
    [[nodiscard]] int pixelSize() const { return m_pixelSize; }
    [[nodiscard]] bool ready() const { return !m_atlas.isNull(); }
    void setWords(const QVariantList& words);
    void setPlayhead(qreal seconds);
    void setLineEnd(qreal seconds);
    void setPixelSize(int pixels);

signals:
    void wordsChanged();
    void playheadChanged();
    void lineEndChanged();
    void pixelSizeChanged();
    void readyChanged();

protected:
    void geometryChange(const QRectF& geometry, const QRectF& oldGeometry) override;
    void updatePolish() override;
    QSGNode* updatePaintNode(QSGNode* oldNode, UpdatePaintNodeData*) override;

private:
    struct Cluster {
        QRectF ink;
        QRectF cell;
        int index;
        int count;
    };
    struct Word {
        qreal start;
        qreal duration;
        bool rtl;
        QRectF bounds;
        QList<Cluster> clusters;
    };

    void layoutLine();

    QVariantList m_words;
    QList<Word> m_layout;
    QImage m_atlas;
    qreal m_playhead = 0;
    qreal m_lineEnd = -1;
    qreal m_settledAt = 0;
    int m_pixelSize = 28;
    int m_clusterCount = 0;
};

} // namespace caelestia::shell::components
