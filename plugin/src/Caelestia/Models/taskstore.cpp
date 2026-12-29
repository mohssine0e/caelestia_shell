#include "taskstore.hpp"

namespace caelestia::shell::models {

using Qt::StringLiterals::operator""_s;

TaskStore::TaskStore(QObject* parent)
    : QObject(parent)
    , m_tasks(new TaskListModel(u"tasks"_s, false, this))
    , m_habits(new TaskListModel(u"habits"_s, true, this)) {}

TaskListModel* TaskStore::tasks() const {
    return m_tasks;
}

TaskListModel* TaskStore::habits() const {
    return m_habits;
}

TaskListModel* TaskStore::forType(const QString& dataType) const {
    return dataType == u"habits"_s ? m_habits : m_tasks;
}

QVariantMap TaskStore::previewCapture(const QString& text) const {
    return m_tasks->previewCapture(text);
}

bool TaskStore::hasTitle(const QString& text) const {
    return m_tasks->hasTitle(text);
}

} // namespace caelestia::shell::models
