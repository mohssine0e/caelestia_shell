#pragma once

#include <qabstractitemmodel.h>
#include <qdatetime.h>
#include <qfilesystemwatcher.h>
#include <qjsonarray.h>
#include <qobject.h>
#include <qqmlintegration.h>
#include <qstringlist.h>
#include <qtimer.h>
#include <qvariant.h>

#include "taskdata.hpp"

namespace caelestia::shell::models {

// One store's live task list (tasks.json or habits.json).
// Owns persistence, filtering, CRUD and habit streak/rollover logic.
// QML binds a ListView directly to this model; each row is a TaskData*.
class TaskListModel : public QAbstractListModel {
    Q_OBJECT
    QML_ELEMENT
    QML_UNCREATABLE("TaskListModel instances can only be retrieved from TaskStore")

    Q_PROPERTY(QString dataType READ dataType CONSTANT)
    Q_PROPERTY(bool habitMode READ habitMode CONSTANT)
    Q_PROPERTY(QString filePath READ filePath CONSTANT)
    Q_PROPERTY(bool loaded READ loaded NOTIFY loadedChanged)
    Q_PROPERTY(int count READ filteredCount NOTIFY filteredChanged)
    Q_PROPERTY(int totalCount READ totalCount NOTIFY tasksChanged)
    Q_PROPERTY(int activeCount READ activeCount NOTIFY tasksChanged)
    Q_PROPERTY(int doneCount READ doneCount NOTIFY tasksChanged)
    Q_PROPERTY(QString statusFilter READ statusFilter WRITE setStatusFilter NOTIFY statusFilterChanged)
    Q_PROPERTY(QString searchQuery READ searchQuery WRITE setSearchQuery NOTIFY searchQueryChanged)
    Q_PROPERTY(QString categoryFilter READ categoryFilter WRITE setCategoryFilter NOTIFY categoryFilterChanged)
    Q_PROPERTY(QStringList categories READ categories NOTIFY tasksChanged)
    Q_PROPERTY(bool paused READ paused WRITE setPaused NOTIFY pausedChanged)
    Q_PROPERTY(QString currentHabitDay READ currentHabitDay NOTIFY currentHabitDayChanged)

public:
    explicit TaskListModel(QString dataType, bool habitMode, QObject* parent = nullptr);
    ~TaskListModel() override;

    [[nodiscard]] int rowCount(const QModelIndex& parent = QModelIndex()) const override;
    [[nodiscard]] QVariant data(const QModelIndex& index, int role = Qt::DisplayRole) const override;
    [[nodiscard]] QHash<int, QByteArray> roleNames() const override;

    [[nodiscard]] QString dataType() const;
    [[nodiscard]] bool habitMode() const;
    [[nodiscard]] QString filePath() const;
    [[nodiscard]] bool loaded() const;
    [[nodiscard]] int filteredCount() const;
    [[nodiscard]] int totalCount() const;
    [[nodiscard]] int activeCount() const;
    [[nodiscard]] int doneCount() const;

    [[nodiscard]] QString statusFilter() const;
    void setStatusFilter(const QString& filter);

    [[nodiscard]] QString searchQuery() const;
    void setSearchQuery(const QString& query);

    [[nodiscard]] QString categoryFilter() const;
    void setCategoryFilter(const QString& filter);

    [[nodiscard]] QStringList categories() const;

    [[nodiscard]] bool paused() const;
    void setPaused(bool paused);

    [[nodiscard]] QString currentHabitDay() const;

    // Filtered-view accessors used by QML delegates and navigation.
    Q_INVOKABLE [[nodiscard]] TaskData* at(int index) const;
    Q_INVOKABLE [[nodiscard]] int indexOfTodoId(const QString& todoId) const;
    Q_INVOKABLE [[nodiscard]] TaskData* taskById(const QString& todoId) const;
    Q_INVOKABLE [[nodiscard]] QString todoIdAt(int index) const;
    Q_INVOKABLE [[nodiscard]] QString subIdAt(int listIndex, int subIdx) const;
    Q_INVOKABLE [[nodiscard]] QString nestedIdAt(int listIndex, int subIdx, int nestedIdx) const;

    // Task CRUD (keyed by todoId).
    Q_INVOKABLE void addTask(const QString& title, const QString& icon = {}, const QString& type = {});
    Q_INVOKABLE void toggleTask(const QString& todoId);
    Q_INVOKABLE void renameTask(const QString& todoId, const QString& newTitle);
    Q_INVOKABLE void deleteTask(const QString& todoId);
    Q_INVOKABLE void moveTask(const QString& todoId, const QString& targetTodoId);

    // Subtask CRUD.
    Q_INVOKABLE void addSubtask(const QString& todoId, const QString& title);
    Q_INVOKABLE void toggleSubtask(const QString& todoId, const QString& subtaskId);
    Q_INVOKABLE void renameSubtask(const QString& todoId, const QString& subtaskId, const QString& newTitle);
    Q_INVOKABLE void deleteSubtask(const QString& todoId, const QString& subtaskId);

    // Nested (depth-2) CRUD.
    Q_INVOKABLE void addNestedSubtask(const QString& todoId, const QString& subtaskId, const QString& title);
    Q_INVOKABLE void toggleNestedSubtask(const QString& todoId, const QString& subtaskId, const QString& nestedId);
    Q_INVOKABLE void renameNestedSubtask(
            const QString& todoId, const QString& subtaskId, const QString& nestedId, const QString& newTitle);
    Q_INVOKABLE void deleteNestedSubtask(const QString& todoId, const QString& subtaskId, const QString& nestedId);

    // Habit rollover.
    Q_INVOKABLE bool applyHabitDayRollover();
    Q_INVOKABLE [[nodiscard]] qint64 msUntilNextReset() const;
    Q_INVOKABLE void reload();

    // Capture-prefix preview for the header field (title/#category/!link).
    Q_INVOKABLE [[nodiscard]] QVariantMap previewCapture(const QString& text) const;
    Q_INVOKABLE [[nodiscard]] bool hasTitle(const QString& text) const;

signals:
    void loadedChanged();
    void statusFilterChanged();
    void searchQueryChanged();
    void categoryFilterChanged();
    void pausedChanged();
    void currentHabitDayChanged();
    void tasksChanged();
    void filteredChanged();

    void taskAdded(const QString& todoId);
    void taskDeleted(const QString& todoId);
    void taskToggled(const QString& todoId, bool done);
    void taskRenamed(const QString& todoId);
    void taskMoved(const QString& todoId);
    void subtaskAdded(const QString& todoId, const QString& subtaskId);
    void subtaskToggled(const QString& todoId, const QString& subtaskId, bool done);
    void subtaskRenamed(const QString& todoId, const QString& subtaskId);
    void subtaskDeleted(const QString& todoId, const QString& subtaskId);
    void nestedSubtaskAdded(const QString& todoId, const QString& subtaskId, const QString& nestedId);
    void nestedSubtaskToggled(
            const QString& todoId, const QString& subtaskId, const QString& nestedId, bool done);
    void nestedSubtaskRenamed(const QString& todoId, const QString& subtaskId, const QString& nestedId);
    void nestedSubtaskDeleted(const QString& todoId, const QString& subtaskId, const QString& nestedId);
    void habitDayRolledOver();

    void errorOccurred(const QString& title, const QString& detail, const QString& severity);

private:
    struct ParsedCapture {
        QString title;
        QString category;
        QString link;
    };
    static ParsedCapture parseCapturePrefix(const QString& text);

    static QString formatDay(const QDate& d);
    static QDate parseDay(const QString& dateStr);
    static QString addDays(const QString& dateStr, int n);
    QString habitDate(qint64 ts = -1) const;
    static QString latestCompletionDate(const QStringList& dates);
    int computeStreak(const TaskData* task, const QString& today) const;
    int computeBuildStreak(const QStringList& dates, double createdAt, const QString& today) const;
    void updateStreaks(TaskData* task) const;
    void updateSubtaskStreak(SubtaskData* sub) const;
    void applySubtaskCompletion(SubtaskData* sub, bool isDone) const;
    void applyHabitCompletion(TaskData* task, bool isDone) const;
    static void syncDone(TaskData* task);
    void recomputeSubtaskFromChildren(SubtaskData* sub);
    static void ensureTaskFields(TaskData* task);
    static void ensureSubtaskFields(SubtaskData* sub);
    static void ensureNestedFields(SubtaskData* nested);
    void afterSubtaskChanged(TaskData* task, SubtaskData* sub);

    void load();
    void rebuildFiltered();
    void scheduleSave();
    void saveNow();
    void backupCorrupt();
    void armRolloverTimer();
    void onFileChanged();

    [[nodiscard]] bool matchesFilter(const TaskData* task) const;
    [[nodiscard]] int indexOfTask(const QString& todoId) const;
    [[nodiscard]] SubtaskData* findSubtask(const TaskData* task, const QString& subtaskId) const;
    [[nodiscard]] SubtaskData* findNested(const SubtaskData* sub, const QString& nestedId) const;
    [[nodiscard]] static QJsonArray serialize(const QList<TaskData*>& tasks);
    void replaceTasks(QList<TaskData*> tasks);

    QString m_dataType;
    bool m_habitMode = false;
    QString m_filePath;
    bool m_loaded = false;
    bool m_paused = false;
    QString m_statusFilter = QStringLiteral("all");
    QString m_searchQuery;
    QString m_categoryFilter = QStringLiteral("all");
    QString m_currentHabitDay;
    QString m_lastLoadedText;

    QList<TaskData*> m_tasks;
    QList<TaskData*> m_filtered;
    QTimer m_saveTimer;
    QTimer m_rolloverTimer;
    QFileSystemWatcher m_watcher;
    bool m_writesAllowed = true;
    bool m_saving = false;
};

} // namespace caelestia::shell::models
