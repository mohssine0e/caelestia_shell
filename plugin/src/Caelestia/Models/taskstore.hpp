#pragma once

#include <qobject.h>
#include <qqmlintegration.h>
#include <qvariant.h>

#include "tasklistmodel.hpp"

namespace caelestia::shell::models {

// Singleton owning the tasks.json and habits.json stores. QML never creates
// TaskListModel directly; it asks the store for the list it wants.
class TaskStore : public QObject {
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

    Q_PROPERTY(caelestia::shell::models::TaskListModel* tasks READ tasks CONSTANT)
    Q_PROPERTY(caelestia::shell::models::TaskListModel* habits READ habits CONSTANT)

public:
    explicit TaskStore(QObject* parent = nullptr);

    [[nodiscard]] TaskListModel* tasks() const;
    [[nodiscard]] TaskListModel* habits() const;

    Q_INVOKABLE [[nodiscard]] TaskListModel* forType(const QString& dataType) const;
    Q_INVOKABLE [[nodiscard]] QVariantMap previewCapture(const QString& text) const;
    Q_INVOKABLE [[nodiscard]] bool hasTitle(const QString& text) const;

private:
    TaskListModel* m_tasks = nullptr;
    TaskListModel* m_habits = nullptr;
};

} // namespace caelestia::shell::models
