#pragma once

#include <qjsonobject.h>
#include <qobject.h>
#include <qqmlintegration.h>
#include <qqmllist.h>
#include <qstringlist.h>

namespace caelestia::shell::models {

// A subtask row. Depth-1 rows may carry `children` (nested, depth-2 leaves).
class SubtaskData : public QObject {
    Q_OBJECT
    QML_ELEMENT
    QML_UNCREATABLE("SubtaskData instances can only be retrieved from a TaskData")

    Q_PROPERTY(QString id READ id WRITE setId NOTIFY idChanged)
    Q_PROPERTY(QString title READ title WRITE setTitle NOTIFY titleChanged)
    Q_PROPERTY(bool done READ done WRITE setDone NOTIFY doneChanged)
    Q_PROPERTY(QString link READ link WRITE setLink NOTIFY linkChanged)
    Q_PROPERTY(int streak READ streak WRITE setStreak NOTIFY streakChanged)
    Q_PROPERTY(int bestStreak READ bestStreak WRITE setBestStreak NOTIFY bestStreakChanged)
    Q_PROPERTY(double createdAt READ createdAt WRITE setCreatedAt NOTIFY createdAtChanged)
    Q_PROPERTY(QStringList completionDates READ completionDates WRITE setCompletionDates NOTIFY completionDatesChanged)
    Q_PROPERTY(QString lastCompletedDate READ lastCompletedDate WRITE setLastCompletedDate NOTIFY
            lastCompletedDateChanged)
    Q_PROPERTY(QQmlListProperty<caelestia::shell::models::SubtaskData> children READ children NOTIFY childrenChanged)
    Q_PROPERTY(int childCount READ childCount NOTIFY childrenChanged)
    Q_PROPERTY(int doneChildCount READ doneChildCount NOTIFY childrenChanged)
    Q_PROPERTY(bool hasChildren READ hasChildren NOTIFY childrenChanged)

public:
    explicit SubtaskData(QObject* parent = nullptr);

    [[nodiscard]] QString id() const;
    void setId(const QString& id);

    [[nodiscard]] QString title() const;
    void setTitle(const QString& title);

    [[nodiscard]] bool done() const;
    void setDone(bool done);

    [[nodiscard]] QString link() const;
    void setLink(const QString& link);

    [[nodiscard]] int streak() const;
    void setStreak(int streak);

    [[nodiscard]] int bestStreak() const;
    void setBestStreak(int bestStreak);

    [[nodiscard]] double createdAt() const;
    void setCreatedAt(double createdAt);

    [[nodiscard]] QStringList completionDates() const;
    void setCompletionDates(const QStringList& dates);

    [[nodiscard]] QString lastCompletedDate() const;
    void setLastCompletedDate(const QString& date);

    [[nodiscard]] QQmlListProperty<SubtaskData> children();
    Q_INVOKABLE [[nodiscard]] SubtaskData* childAt(int index) const;
    [[nodiscard]] const QList<SubtaskData*>& childrenList() const;
    [[nodiscard]] QList<SubtaskData*>& childrenList();
    [[nodiscard]] int childCount() const;
    [[nodiscard]] int doneChildCount() const;
    [[nodiscard]] bool hasChildren() const;

    void addChild(SubtaskData* child);
    void insertChild(int index, SubtaskData* child);
    void removeChildAt(int index);

    [[nodiscard]] QJsonObject toJson() const;
    static SubtaskData* fromJson(const QJsonObject& obj, QObject* parent);

signals:
    void idChanged();
    void titleChanged();
    void doneChanged();
    void linkChanged();
    void streakChanged();
    void bestStreakChanged();
    void createdAtChanged();
    void completionDatesChanged();
    void lastCompletedDateChanged();
    void childrenChanged();

private:
    void notifyChildren();

    QString m_id;
    QString m_title;
    bool m_done = false;
    QString m_link;
    int m_streak = 0;
    int m_bestStreak = 0;
    double m_createdAt = 0;
    QStringList m_completionDates;
    QString m_lastCompletedDate;
    QList<SubtaskData*> m_children;
};

// A top-level task or habit.
class TaskData : public QObject {
    Q_OBJECT
    QML_ELEMENT
    QML_UNCREATABLE("TaskData instances can only be retrieved from a TaskListModel")

    Q_PROPERTY(QString todoId READ todoId WRITE setTodoId NOTIFY todoIdChanged)
    Q_PROPERTY(QString title READ title WRITE setTitle NOTIFY titleChanged)
    Q_PROPERTY(bool done READ done WRITE setDone NOTIFY doneChanged)
    Q_PROPERTY(QString type READ type WRITE setType NOTIFY typeChanged)
    Q_PROPERTY(QString icon READ icon WRITE setIcon NOTIFY iconChanged)
    Q_PROPERTY(QString category READ category WRITE setCategory NOTIFY categoryChanged)
    Q_PROPERTY(QString link READ link WRITE setLink NOTIFY linkChanged)
    Q_PROPERTY(int streak READ streak WRITE setStreak NOTIFY streakChanged)
    Q_PROPERTY(int bestStreak READ bestStreak WRITE setBestStreak NOTIFY bestStreakChanged)
    Q_PROPERTY(double createdAt READ createdAt WRITE setCreatedAt NOTIFY createdAtChanged)
    Q_PROPERTY(QStringList completionDates READ completionDates WRITE setCompletionDates NOTIFY completionDatesChanged)
    Q_PROPERTY(QString lastCompletedDate READ lastCompletedDate WRITE setLastCompletedDate NOTIFY
            lastCompletedDateChanged)
    Q_PROPERTY(QQmlListProperty<caelestia::shell::models::SubtaskData> subtasks READ subtasks NOTIFY subtasksChanged)
    Q_PROPERTY(int subCount READ subCount NOTIFY subtasksChanged)
    Q_PROPERTY(int doneSubCount READ doneSubCount NOTIFY subtasksChanged)
    Q_PROPERTY(qreal progress READ progress NOTIFY subtasksChanged)
    Q_PROPERTY(bool partial READ partial NOTIFY subtasksChanged)
    Q_PROPERTY(bool hasSubtasks READ hasSubtasks NOTIFY subtasksChanged)

public:
    explicit TaskData(QObject* parent = nullptr);

    [[nodiscard]] QString todoId() const;
    void setTodoId(const QString& todoId);

    [[nodiscard]] QString title() const;
    void setTitle(const QString& title);

    [[nodiscard]] bool done() const;
    void setDone(bool done);

    [[nodiscard]] QString type() const;
    void setType(const QString& type);

    [[nodiscard]] QString icon() const;
    void setIcon(const QString& icon);

    [[nodiscard]] QString category() const;
    void setCategory(const QString& category);

    [[nodiscard]] QString link() const;
    void setLink(const QString& link);

    [[nodiscard]] int streak() const;
    void setStreak(int streak);

    [[nodiscard]] int bestStreak() const;
    void setBestStreak(int bestStreak);

    [[nodiscard]] double createdAt() const;
    void setCreatedAt(double createdAt);

    [[nodiscard]] QStringList completionDates() const;
    void setCompletionDates(const QStringList& dates);

    [[nodiscard]] QString lastCompletedDate() const;
    void setLastCompletedDate(const QString& date);

    [[nodiscard]] QQmlListProperty<SubtaskData> subtasks();
    Q_INVOKABLE [[nodiscard]] SubtaskData* subtaskAt(int index) const;
    [[nodiscard]] const QList<SubtaskData*>& subtaskList() const;
    [[nodiscard]] QList<SubtaskData*>& subtaskList();
    [[nodiscard]] int subCount() const;
    [[nodiscard]] int doneSubCount() const;
    [[nodiscard]] qreal progress() const;
    [[nodiscard]] bool partial() const;
    [[nodiscard]] bool hasSubtasks() const;

    void addSubtask(SubtaskData* subtask);
    void insertSubtask(int index, SubtaskData* subtask);
    void removeSubtaskAt(int index);
    void notifySubtasks();

    [[nodiscard]] QJsonObject toJson() const;
    static TaskData* fromJson(const QJsonObject& obj, QObject* parent);

signals:
    void todoIdChanged();
    void titleChanged();
    void doneChanged();
    void typeChanged();
    void iconChanged();
    void categoryChanged();
    void linkChanged();
    void streakChanged();
    void bestStreakChanged();
    void createdAtChanged();
    void completionDatesChanged();
    void lastCompletedDateChanged();
    void subtasksChanged();

private:
    QString m_todoId;
    QString m_title;
    bool m_done = false;
    QString m_type;
    QString m_icon;
    QString m_category;
    QString m_link;
    int m_streak = 0;
    int m_bestStreak = 0;
    double m_createdAt = 0;
    QStringList m_completionDates;
    QString m_lastCompletedDate;
    QList<SubtaskData*> m_subtasks;
};

} // namespace caelestia::shell::models
