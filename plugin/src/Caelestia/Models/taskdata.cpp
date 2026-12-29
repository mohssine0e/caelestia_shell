#include "taskdata.hpp"

#include <qjsonarray.h>

#include <cmath>
#include <utility>

namespace caelestia::shell::models {

using Qt::StringLiterals::operator""_s;

namespace {

QStringList datesFromJson(const QJsonValue& value) {
    QStringList out;
    for (const auto& item : value.toArray())
        out << item.toString();
    return out;
}

QJsonArray datesToJson(const QStringList& dates) {
    QJsonArray out;
    for (const auto& d : dates)
        out << d;
    return out;
}

} // namespace

SubtaskData::SubtaskData(QObject* parent)
    : QObject(parent) {}

QString SubtaskData::id() const {
    return m_id;
}

void SubtaskData::setId(const QString& id) {
    if (m_id == id)
        return;
    m_id = id;
    emit idChanged();
}

QString SubtaskData::title() const {
    return m_title;
}

void SubtaskData::setTitle(const QString& title) {
    if (m_title == title)
        return;
    m_title = title;
    emit titleChanged();
}

bool SubtaskData::done() const {
    return m_done;
}

void SubtaskData::setDone(bool done) {
    if (m_done == done)
        return;
    m_done = done;
    emit doneChanged();
}

QString SubtaskData::link() const {
    return m_link;
}

void SubtaskData::setLink(const QString& link) {
    if (m_link == link)
        return;
    m_link = link;
    emit linkChanged();
}

int SubtaskData::streak() const {
    return m_streak;
}

void SubtaskData::setStreak(int streak) {
    if (m_streak == streak)
        return;
    m_streak = streak;
    emit streakChanged();
}

int SubtaskData::bestStreak() const {
    return m_bestStreak;
}

void SubtaskData::setBestStreak(int bestStreak) {
    if (m_bestStreak == bestStreak)
        return;
    m_bestStreak = bestStreak;
    emit bestStreakChanged();
}

double SubtaskData::createdAt() const {
    return m_createdAt;
}

void SubtaskData::setCreatedAt(double createdAt) {
    if (std::abs(m_createdAt - createdAt) < 0.5)
        return;
    m_createdAt = createdAt;
    emit createdAtChanged();
}

QStringList SubtaskData::completionDates() const {
    return m_completionDates;
}

void SubtaskData::setCompletionDates(const QStringList& dates) {
    if (m_completionDates == dates)
        return;
    m_completionDates = dates;
    emit completionDatesChanged();
}

QString SubtaskData::lastCompletedDate() const {
    return m_lastCompletedDate;
}

void SubtaskData::setLastCompletedDate(const QString& date) {
    if (m_lastCompletedDate == date)
        return;
    m_lastCompletedDate = date;
    emit lastCompletedDateChanged();
}

QQmlListProperty<SubtaskData> SubtaskData::children() {
    return { this, nullptr,
        [](auto* p) {
            return static_cast<qsizetype>(static_cast<SubtaskData*>(p->object)->m_children.size());
        },
        [](auto* p, qsizetype i) {
            return static_cast<SubtaskData*>(p->object)->m_children.at(i);
        } };
}

SubtaskData* SubtaskData::childAt(int index) const {
    if (index < 0 || index >= m_children.size())
        return nullptr;
    return m_children.at(index);
}

const QList<SubtaskData*>& SubtaskData::childrenList() const {
    return m_children;
}

QList<SubtaskData*>& SubtaskData::childrenList() {
    return m_children;
}

int SubtaskData::childCount() const {
    return static_cast<int>(m_children.size());
}

int SubtaskData::doneChildCount() const {
    int done = 0;
    for (const auto* c : m_children) {
        if (c->done())
            done++;
    }
    return done;
}

bool SubtaskData::hasChildren() const {
    return !m_children.isEmpty();
}

void SubtaskData::addChild(SubtaskData* child) {
    insertChild(static_cast<int>(m_children.size()), child);
}

void SubtaskData::insertChild(int index, SubtaskData* child) {
    if (!child)
        return;
    child->setParent(this);
    m_children.insert(qBound(0, index, static_cast<int>(m_children.size())), child);
    connect(child, &SubtaskData::doneChanged, this, &SubtaskData::notifyChildren);
    notifyChildren();
}

void SubtaskData::removeChildAt(int index) {
    if (index < 0 || index >= m_children.size())
        return;
    auto* child = m_children.takeAt(index);
    disconnect(child, nullptr, this, nullptr);
    child->deleteLater();
    notifyChildren();
}

void SubtaskData::notifyChildren() {
    emit childrenChanged();
}

QJsonObject SubtaskData::toJson() const {
    QJsonObject obj;
    obj[u"id"_s] = m_id;
    obj[u"title"_s] = m_title;
    obj[u"done"_s] = m_done;
    obj[u"link"_s] = m_link;
    obj[u"streak"_s] = m_streak;
    obj[u"bestStreak"_s] = m_bestStreak;
    obj[u"createdAt"_s] = m_createdAt;
    obj[u"completionDates"_s] = datesToJson(m_completionDates);
    obj[u"lastCompletedDate"_s] = m_lastCompletedDate.isEmpty() ? QJsonValue(QJsonValue::Null) : QJsonValue(m_lastCompletedDate);
    QJsonArray kids;
    for (const auto* c : m_children)
        kids << c->toJson();
    obj[u"children"_s] = kids;
    return obj;
}

SubtaskData* SubtaskData::fromJson(const QJsonObject& obj, QObject* parent) {
    auto* sub = new SubtaskData(parent);
    sub->setId(obj[u"id"_s].toString());
    sub->setTitle(obj[u"title"_s].toString());
    sub->setDone(obj[u"done"_s].toBool(false));
    sub->setLink(obj[u"link"_s].toString());
    sub->setStreak(obj[u"streak"_s].toInt(0));
    sub->setBestStreak(obj[u"bestStreak"_s].toInt(0));
    sub->setCreatedAt(obj[u"createdAt"_s].toDouble(0));
    sub->setCompletionDates(datesFromJson(obj[u"completionDates"_s]));
    const auto last = obj[u"lastCompletedDate"_s];
    const auto legacyLast = obj[u"lastCompleted"_s];
    sub->setLastCompletedDate(last.isString() ? last.toString()
                                              : (legacyLast.isString() ? legacyLast.toString() : QString()));
    for (const auto& child : obj[u"children"_s].toArray())
        sub->addChild(SubtaskData::fromJson(child.toObject(), nullptr));
    return sub;
}

TaskData::TaskData(QObject* parent)
    : QObject(parent) {}

QString TaskData::todoId() const {
    return m_todoId;
}

void TaskData::setTodoId(const QString& todoId) {
    if (m_todoId == todoId)
        return;
    m_todoId = todoId;
    emit todoIdChanged();
}

QString TaskData::title() const {
    return m_title;
}

void TaskData::setTitle(const QString& title) {
    if (m_title == title)
        return;
    m_title = title;
    emit titleChanged();
}

bool TaskData::done() const {
    return m_done;
}

void TaskData::setDone(bool done) {
    if (m_done == done)
        return;
    m_done = done;
    emit doneChanged();
    emit subtasksChanged();
}

QString TaskData::type() const {
    return m_type;
}

void TaskData::setType(const QString& type) {
    if (m_type == type)
        return;
    m_type = type;
    emit typeChanged();
}

QString TaskData::icon() const {
    return m_icon;
}

void TaskData::setIcon(const QString& icon) {
    if (m_icon == icon)
        return;
    m_icon = icon;
    emit iconChanged();
}

QString TaskData::category() const {
    return m_category;
}

void TaskData::setCategory(const QString& category) {
    if (m_category == category)
        return;
    m_category = category;
    emit categoryChanged();
}

QString TaskData::link() const {
    return m_link;
}

void TaskData::setLink(const QString& link) {
    if (m_link == link)
        return;
    m_link = link;
    emit linkChanged();
}

int TaskData::streak() const {
    return m_streak;
}

void TaskData::setStreak(int streak) {
    if (m_streak == streak)
        return;
    m_streak = streak;
    emit streakChanged();
}

int TaskData::bestStreak() const {
    return m_bestStreak;
}

void TaskData::setBestStreak(int bestStreak) {
    if (m_bestStreak == bestStreak)
        return;
    m_bestStreak = bestStreak;
    emit bestStreakChanged();
}

double TaskData::createdAt() const {
    return m_createdAt;
}

void TaskData::setCreatedAt(double createdAt) {
    if (std::abs(m_createdAt - createdAt) < 0.5)
        return;
    m_createdAt = createdAt;
    emit createdAtChanged();
}

QStringList TaskData::completionDates() const {
    return m_completionDates;
}

void TaskData::setCompletionDates(const QStringList& dates) {
    if (m_completionDates == dates)
        return;
    m_completionDates = dates;
    emit completionDatesChanged();
}

QString TaskData::lastCompletedDate() const {
    return m_lastCompletedDate;
}

void TaskData::setLastCompletedDate(const QString& date) {
    if (m_lastCompletedDate == date)
        return;
    m_lastCompletedDate = date;
    emit lastCompletedDateChanged();
}

QQmlListProperty<SubtaskData> TaskData::subtasks() {
    return { this, nullptr,
        [](auto* p) {
            return static_cast<qsizetype>(static_cast<TaskData*>(p->object)->m_subtasks.size());
        },
        [](auto* p, qsizetype i) {
            return static_cast<TaskData*>(p->object)->m_subtasks.at(i);
        } };
}

SubtaskData* TaskData::subtaskAt(int index) const {
    if (index < 0 || index >= m_subtasks.size())
        return nullptr;
    return m_subtasks.at(index);
}

const QList<SubtaskData*>& TaskData::subtaskList() const {
    return m_subtasks;
}

QList<SubtaskData*>& TaskData::subtaskList() {
    return m_subtasks;
}

int TaskData::subCount() const {
    return static_cast<int>(m_subtasks.size());
}

int TaskData::doneSubCount() const {
    int done = 0;
    for (const auto* s : m_subtasks) {
        if (s->done())
            done++;
    }
    return done;
}

qreal TaskData::progress() const {
    if (m_subtasks.isEmpty())
        return m_done ? 1.0 : 0.0;
    return static_cast<qreal>(doneSubCount()) / static_cast<qreal>(m_subtasks.size());
}

bool TaskData::partial() const {
    const int d = doneSubCount();
    return d > 0 && d < m_subtasks.size();
}

bool TaskData::hasSubtasks() const {
    return !m_subtasks.isEmpty();
}

void TaskData::addSubtask(SubtaskData* subtask) {
    insertSubtask(static_cast<int>(m_subtasks.size()), subtask);
}

void TaskData::insertSubtask(int index, SubtaskData* subtask) {
    if (!subtask)
        return;
    subtask->setParent(this);
    m_subtasks.insert(qBound(0, index, static_cast<int>(m_subtasks.size())), subtask);
    connect(subtask, &SubtaskData::doneChanged, this, &TaskData::notifySubtasks);
    connect(subtask, &SubtaskData::childrenChanged, this, &TaskData::notifySubtasks);
    notifySubtasks();
}

void TaskData::removeSubtaskAt(int index) {
    if (index < 0 || index >= m_subtasks.size())
        return;
    auto* sub = m_subtasks.takeAt(index);
    disconnect(sub, nullptr, this, nullptr);
    sub->deleteLater();
    notifySubtasks();
}

void TaskData::notifySubtasks() {
    emit subtasksChanged();
}

QJsonObject TaskData::toJson() const {
    QJsonObject obj;
    obj[u"todoId"_s] = m_todoId;
    obj[u"title"_s] = m_title;
    obj[u"done"_s] = m_done;
    obj[u"type"_s] = m_type;
    obj[u"icon"_s] = m_icon.isEmpty() ? QJsonValue(QJsonValue::Null) : QJsonValue(m_icon);
    obj[u"category"_s] = m_category;
    obj[u"link"_s] = m_link;
    obj[u"streak"_s] = m_streak;
    obj[u"bestStreak"_s] = m_bestStreak;
    obj[u"createdAt"_s] = m_createdAt;
    obj[u"completionDates"_s] = datesToJson(m_completionDates);
    obj[u"lastCompletedDate"_s] = m_lastCompletedDate.isEmpty() ? QJsonValue(QJsonValue::Null) : QJsonValue(m_lastCompletedDate);
    QJsonArray subs;
    for (const auto* s : m_subtasks)
        subs << s->toJson();
    obj[u"subtasks"_s] = subs;
    return obj;
}

TaskData* TaskData::fromJson(const QJsonObject& obj, QObject* parent) {
    auto* task = new TaskData(parent);
    task->setTodoId(obj[u"todoId"_s].toString());
    task->setTitle(obj[u"title"_s].toString());
    task->setDone(obj[u"done"_s].toBool(false));
    task->setType(obj[u"type"_s].toString());
    const auto icon = obj[u"icon"_s];
    task->setIcon(icon.isString() ? icon.toString() : QString());
    task->setCategory(obj[u"category"_s].toString());
    task->setLink(obj[u"link"_s].toString());
    task->setStreak(obj[u"streak"_s].toInt(0));
    task->setBestStreak(obj[u"bestStreak"_s].toInt(0));
    task->setCreatedAt(obj[u"createdAt"_s].toDouble(0));
    task->setCompletionDates(datesFromJson(obj[u"completionDates"_s]));
    const auto last = obj[u"lastCompletedDate"_s];
    const auto legacyLast = obj[u"lastCompleted"_s];
    task->setLastCompletedDate(last.isString() ? last.toString()
                                               : (legacyLast.isString() ? legacyLast.toString() : QString()));
    for (const auto& sub : obj[u"subtasks"_s].toArray())
        task->addSubtask(SubtaskData::fromJson(sub.toObject(), nullptr));
    return task;
}

} // namespace caelestia::shell::models
