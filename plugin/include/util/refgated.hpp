#pragma once

#include <qhash.h>
#include <qobject.h>

#include <utility>

namespace util {

// Defers deletion until every QML delegate holding a ref is destroyed
class RefGated : public QObject {
    Q_OBJECT

public:
    using QObject::QObject;

    Q_INVOKABLE void ref(QObject* ref) {
        if (m_refs.contains(ref))
            return;

        auto conn = QObject::connect(
            ref, &QObject::destroyed, this,
            [this, ref] {
                dropRef(ref);
            },
            Qt::SingleShotConnection);
        m_refs.insert(ref, std::move(conn));
    }

    Q_INVOKABLE void unref(QObject* ref) {
        const auto it = m_refs.constFind(ref);
        if (it == m_refs.constEnd())
            return;

        QObject::disconnect(it.value());
        dropRef(ref);
    }

protected:
    void release() {
        m_released = true;
        if (m_refs.isEmpty())
            deleteLater();
    }

    [[nodiscard]] bool released() const {
        return m_released;
    }

private:
    bool m_released = false;
    QHash<QObject*, QMetaObject::Connection> m_refs;

    void dropRef(QObject* ref) {
        if (m_refs.remove(ref) && m_released && m_refs.isEmpty())
            deleteLater();
    }
};

} // namespace util
