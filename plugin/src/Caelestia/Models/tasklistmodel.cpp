#include "tasklistmodel.hpp"

#include <qdatetime.h>
#include <qdir.h>
#include <qfile.h>
#include <qfileinfo.h>
#include <qjsondocument.h>
#include <qjsonobject.h>
#include <qloggingcategory.h>
#include <qrandom.h>
#include <qregularexpression.h>
#include <qsavefile.h>
#include <qstandardpaths.h>

#include <algorithm>
#include <utility>

namespace caelestia::shell::models {

using Qt::StringLiterals::operator""_s;
using Qt::StringLiterals::operator""_ba;

namespace {

constexpr int k_resetHour = 2;
constexpr int k_saveDebounceMs = 400;

QString newId() {
    return QString::number(QDateTime::currentMSecsSinceEpoch()) + u"-"_s
            + QString::number(QRandomGenerator::global()->bounded(1000000));
}

bool hasLegacyKeys(const QJsonObject& o) {
    return o.contains(u"minutes"_s) || o.contains(u"pinned"_s) || o.contains(u"priority"_s)
            || o.contains(u"completions"_s) || o.contains(u"lastCompleted"_s);
}

bool needsSubMigration(const QJsonObject& o);

bool needsTaskMigration(const QJsonObject& o) {
    if (hasLegacyKeys(o))
        return true;
    for (const auto& key : { u"subtasks"_s, u"todoId"_s, u"title"_s, u"done"_s, u"type"_s, u"icon"_s, u"streak"_s,
                 u"bestStreak"_s, u"createdAt"_s, u"completionDates"_s, u"lastCompletedDate"_s, u"link"_s,
                 u"category"_s }) {
        if (!o.contains(key))
            return true;
    }
    for (const auto& sub : o[u"subtasks"_s].toArray()) {
        if (needsSubMigration(sub.toObject()))
            return true;
    }
    return false;
}

bool needsSubMigration(const QJsonObject& o) {
    if (hasLegacyKeys(o))
        return true;
    for (const auto& key : { u"id"_s, u"title"_s, u"done"_s, u"streak"_s, u"bestStreak"_s, u"createdAt"_s,
                 u"completionDates"_s, u"lastCompletedDate"_s, u"link"_s, u"children"_s }) {
        if (!o.contains(key))
            return true;
    }
    if (o[u"id"_s].toString().isEmpty())
        return true;
    for (const auto& child : o[u"children"_s].toArray()) {
        const auto c = child.toObject();
        if (needsSubMigration(c))
            return true;
    }
    return false;
}

QStringList sortedCategories(const QList<TaskData*>& tasks) {
    QStringList out;
    for (const auto* t : tasks) {
        const QString c = t->category().trimmed();
        if (!c.isEmpty() && !out.contains(c))
            out << c;
    }
    std::sort(out.begin(), out.end());
    return out;
}

} // namespace

TaskListModel::TaskListModel(QString dataType, bool habitMode, QObject* parent)
    : QAbstractListModel(parent)
    , m_dataType(std::move(dataType))
    , m_habitMode(habitMode) {
    const QString dir = QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation)
            + u"/caelestia/tasks"_s;
    m_filePath = dir + u"/"_s + m_dataType + u".json"_s;

    QDir().mkpath(dir);
    m_watcher.addPath(dir);
    connect(&m_watcher, &QFileSystemWatcher::directoryChanged, this, &TaskListModel::onFileChanged);

    m_saveTimer.setSingleShot(true);
    m_saveTimer.setInterval(k_saveDebounceMs);
    connect(&m_saveTimer, &QTimer::timeout, this, &TaskListModel::saveNow);

    m_rolloverTimer.setSingleShot(true);
    connect(&m_rolloverTimer, &QTimer::timeout, this, [this] {
        applyHabitDayRollover();
        armRolloverTimer();
    });

    load();
}

TaskListModel::~TaskListModel() = default;

int TaskListModel::rowCount(const QModelIndex& parent) const {
    return parent.isValid() ? 0 : static_cast<int>(m_filtered.size());
}

QVariant TaskListModel::data(const QModelIndex& index, int role) const {
    if (!index.isValid() || index.row() < 0 || index.row() >= m_filtered.size())
        return {};
    if (role == Qt::UserRole)
        return QVariant::fromValue(m_filtered.at(index.row()));
    return {};
}

QHash<int, QByteArray> TaskListModel::roleNames() const {
    return { { Qt::UserRole, "modelData"_ba } };
}

QString TaskListModel::dataType() const {
    return m_dataType;
}

bool TaskListModel::habitMode() const {
    return m_habitMode;
}

QString TaskListModel::filePath() const {
    return m_filePath;
}

bool TaskListModel::loaded() const {
    return m_loaded;
}

int TaskListModel::filteredCount() const {
    return static_cast<int>(m_filtered.size());
}

int TaskListModel::totalCount() const {
    return static_cast<int>(m_tasks.size());
}

int TaskListModel::activeCount() const {
    int count = 0;
    for (const auto* t : m_tasks) {
        if (!t->done())
            count++;
    }
    return count;
}

int TaskListModel::doneCount() const {
    return totalCount() - activeCount();
}

QString TaskListModel::statusFilter() const {
    return m_statusFilter;
}

void TaskListModel::setStatusFilter(const QString& filter) {
    if (m_statusFilter == filter)
        return;
    m_statusFilter = filter;
    emit statusFilterChanged();
    rebuildFiltered();
}

QString TaskListModel::searchQuery() const {
    return m_searchQuery;
}

void TaskListModel::setSearchQuery(const QString& query) {
    if (m_searchQuery == query)
        return;
    m_searchQuery = query;
    emit searchQueryChanged();
    rebuildFiltered();
}

QString TaskListModel::categoryFilter() const {
    return m_categoryFilter;
}

void TaskListModel::setCategoryFilter(const QString& filter) {
    if (m_categoryFilter == filter)
        return;
    m_categoryFilter = filter;
    emit categoryFilterChanged();
    rebuildFiltered();
}

QStringList TaskListModel::categories() const {
    return sortedCategories(m_tasks);
}

bool TaskListModel::paused() const {
    return m_paused;
}

void TaskListModel::setPaused(bool paused) {
    if (m_paused == paused)
        return;
    m_paused = paused;
    emit pausedChanged();
}

QString TaskListModel::currentHabitDay() const {
    return m_currentHabitDay;
}

TaskData* TaskListModel::at(int index) const {
    if (index < 0 || index >= m_filtered.size())
        return nullptr;
    return m_filtered.at(index);
}

int TaskListModel::indexOfTodoId(const QString& todoId) const {
    for (int i = 0; i < m_filtered.size(); i++) {
        if (m_filtered.at(i)->todoId() == todoId)
            return i;
    }
    return -1;
}

TaskData* TaskListModel::taskById(const QString& todoId) const {
    for (auto* t : m_tasks) {
        if (t->todoId() == todoId)
            return t;
    }
    return nullptr;
}

QString TaskListModel::todoIdAt(int index) const {
    const auto* t = at(index);
    return t ? t->todoId() : QString();
}

QString TaskListModel::subIdAt(int listIndex, int subIdx) const {
    const auto* t = at(listIndex);
    if (!t || subIdx < 0 || subIdx >= t->subtaskList().size())
        return {};
    return t->subtaskList().at(subIdx)->id();
}

QString TaskListModel::nestedIdAt(int listIndex, int subIdx, int nestedIdx) const {
    const auto* t = at(listIndex);
    if (!t || subIdx < 0 || subIdx >= t->subtaskList().size())
        return {};
    const auto* sub = t->subtaskList().at(subIdx);
    if (nestedIdx < 0 || nestedIdx >= sub->childrenList().size())
        return {};
    return sub->childrenList().at(nestedIdx)->id();
}

int TaskListModel::indexOfTask(const QString& todoId) const {
    for (int i = 0; i < m_tasks.size(); i++) {
        if (m_tasks.at(i)->todoId() == todoId)
            return i;
    }
    return -1;
}

SubtaskData* TaskListModel::findSubtask(const TaskData* task, const QString& subtaskId) const {
    if (!task)
        return nullptr;
    for (auto* s : task->subtaskList()) {
        if (s->id() == subtaskId)
            return s;
    }
    return nullptr;
}

SubtaskData* TaskListModel::findNested(const SubtaskData* sub, const QString& nestedId) const {
    if (!sub)
        return nullptr;
    for (auto* c : sub->childrenList()) {
        if (c->id() == nestedId)
            return c;
    }
    return nullptr;
}

// ── Capture parsing ──

TaskListModel::ParsedCapture TaskListModel::parseCapturePrefix(const QString& text) {
    static const QRegularExpression bangRe(uR"(!(\S+))"_s);
    static const QRegularExpression schemeRe(uR"(^https?://)"_s, QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression trailingRe(uR"([.,;:!?)\]}'"]+$)"_s);
    static const QRegularExpression bareUrlRe(uR"(https?://\S+)"_s, QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression catRe(uR"(#[A-Za-z][A-Za-z0-9_-]*)"_s);
    static const QRegularExpression wsRe(uR"(\s+)"_s);

    ParsedCapture out;
    QString title = text.trimmed();

    const auto bang = bangRe.match(title);
    if (bang.hasMatch()) {
        QString raw = bang.captured(1);
        raw.remove(trailingRe);
        if (!raw.isEmpty() && (schemeRe.match(raw).hasMatch() || raw.contains(u'.'))) {
            out.link = schemeRe.match(raw).hasMatch() ? raw : u"https://"_s + raw;
            title.replace(bang.capturedStart(), bang.capturedLength(), u" "_s);
        }
    }

    if (out.link.isEmpty()) {
        const auto url = bareUrlRe.match(title);
        if (url.hasMatch()) {
            QString raw = url.captured(0);
            raw.remove(trailingRe);
            if (!raw.isEmpty()) {
                out.link = raw;
                title.replace(bareUrlRe, u" "_s);
            }
        }
    }

    const auto cat = catRe.match(title);
    if (cat.hasMatch()) {
        out.category = cat.captured(0).mid(1).toLower();
        title.replace(catRe, u" "_s);
    }

    title.replace(wsRe, u" "_s);
    out.title = title.trimmed();
    return out;
}

bool TaskListModel::hasTitle(const QString& text) const {
    return !parseCapturePrefix(text).title.isEmpty();
}

QVariantMap TaskListModel::previewCapture(const QString& text) const {
    const ParsedCapture parsed = parseCapturePrefix(text);
    QVariantMap out;
    out.insert(u"title"_s, parsed.title);
    out.insert(u"category"_s, parsed.category);
    out.insert(u"link"_s, parsed.link);
    out.insert(u"hasTitle"_s, !parsed.title.isEmpty());
    return out;
}

// ── Dates / habits ──

QString TaskListModel::formatDay(const QDate& d) {
    return d.toString(u"yyyy-MM-dd"_s);
}

QDate TaskListModel::parseDay(const QString& dateStr) {
    return QDate::fromString(dateStr, Qt::ISODate);
}

QString TaskListModel::addDays(const QString& dateStr, int n) {
    return formatDay(parseDay(dateStr).addDays(n));
}

QString TaskListModel::habitDate(qint64 ts) const {
    QDateTime dt = ts < 0 ? QDateTime::currentDateTime() : QDateTime::fromMSecsSinceEpoch(ts);
    if (dt.time().hour() < k_resetHour)
        dt = dt.addDays(-1);
    return formatDay(dt.date());
}

qint64 TaskListModel::msUntilNextReset() const {
    const QDateTime now = QDateTime::currentDateTime();
    QDateTime next(now.date(), QTime(k_resetHour, 0, 0));
    if (now >= next)
        next = next.addDays(1);
    return qMax<qint64>(0, now.msecsTo(next));
}

QString TaskListModel::latestCompletionDate(const QStringList& dates) {
    QString latest;
    for (const auto& d : dates) {
        if (latest.isEmpty() || d > latest)
            latest = d;
    }
    return latest;
}

int TaskListModel::computeStreak(const TaskData* task, const QString& today) const {
    const QStringList stored = task->completionDates();
    const bool isAvoid = task->type() == u"avoid"_s;
    QString cursor = today;

    QString floor;
    bool hasFloor = false;
    if (task->createdAt() > 0) {
        floor = habitDate(static_cast<qint64>(task->createdAt()));
        hasFloor = true;
    } else if (isAvoid) {
        floor = cursor;
        hasFloor = true;
    }

    if (isAvoid && cursor < floor)
        return 0;

    auto countsFor = [&](const QString& d) {
        const bool inHistory = stored.contains(d);
        return isAvoid ? !inHistory : inHistory;
    };

    if (!countsFor(cursor)) {
        if (isAvoid)
            return 0;
        cursor = addDays(cursor, -1);
        if ((hasFloor && cursor < floor) || !countsFor(cursor))
            return 0;
    }

    int streak = 0;
    while (countsFor(cursor) && (!hasFloor || cursor >= floor)) {
        streak++;
        cursor = addDays(cursor, -1);
    }
    return streak;
}

int TaskListModel::computeBuildStreak(const QStringList& dates, double createdAt, const QString& today) const {
    QString cursor = today;
    QString floor;
    bool hasFloor = false;
    if (createdAt > 0) {
        floor = habitDate(static_cast<qint64>(createdAt));
        hasFloor = true;
    }

    auto has = [&](const QString& d) {
        return dates.contains(d);
    };

    if (!has(cursor)) {
        cursor = addDays(cursor, -1);
        if ((hasFloor && cursor < floor) || !has(cursor))
            return 0;
    }

    int streak = 0;
    while (has(cursor) && (!hasFloor || cursor >= floor)) {
        streak++;
        cursor = addDays(cursor, -1);
    }
    return streak;
}

void TaskListModel::updateStreaks(TaskData* task) const {
    const int s = computeStreak(task, habitDate());
    task->setStreak(s);
    task->setBestStreak(qMax(task->bestStreak(), s));
    task->setLastCompletedDate(latestCompletionDate(task->completionDates()));
}

void TaskListModel::updateSubtaskStreak(SubtaskData* sub) const {
    const QString today = habitDate();
    const int s = computeBuildStreak(sub->completionDates(), sub->createdAt(), today);
    sub->setStreak(s);
    sub->setBestStreak(qMax(sub->bestStreak(), s));
    sub->setLastCompletedDate(latestCompletionDate(sub->completionDates()));
}

void TaskListModel::applySubtaskCompletion(SubtaskData* sub, bool isDone) const {
    if (!sub)
        return;
    const QString today = habitDate();
    QStringList dates = sub->completionDates();
    if (isDone && !dates.contains(today))
        dates << today;
    else if (!isDone)
        dates.removeAll(today);
    sub->setCompletionDates(dates);
    updateSubtaskStreak(sub);
}

void TaskListModel::applyHabitCompletion(TaskData* task, bool isDone) const {
    const QString today = habitDate();
    QStringList completions = task->completionDates();
    const bool shouldBeInHistory = task->type() == u"avoid"_s ? !isDone : isDone;
    if (shouldBeInHistory && !completions.contains(today))
        completions << today;
    else if (!shouldBeInHistory)
        completions.removeAll(today);
    task->setCompletionDates(completions);
    updateStreaks(task);
}

void TaskListModel::syncDone(TaskData* task) {
    if (!task || !task->hasSubtasks())
        return;
    bool allDone = true;
    for (const auto* s : task->subtaskList()) {
        if (!s->done()) {
            allDone = false;
            break;
        }
    }
    task->setDone(allDone);
}

void TaskListModel::recomputeSubtaskFromChildren(SubtaskData* sub) {
    if (!sub || !sub->hasChildren())
        return;
    bool allDone = true;
    for (const auto* c : sub->childrenList()) {
        if (!c->done()) {
            allDone = false;
            break;
        }
    }
    if (sub->done() != allDone)
        sub->setDone(allDone);
    applySubtaskCompletion(sub, sub->done());
}

void TaskListModel::ensureNestedFields(SubtaskData* n) {
    if (!n)
        return;
    if (n->id().isEmpty())
        n->setId(newId());
    if (n->streak() < 0)
        n->setStreak(0);
    if (n->bestStreak() < 0)
        n->setBestStreak(n->streak());
    if (n->createdAt() <= 0)
        n->setCreatedAt(static_cast<double>(QDateTime::currentMSecsSinceEpoch()));
}

void TaskListModel::ensureSubtaskFields(SubtaskData* sub) {
    if (!sub)
        return;
    if (sub->id().isEmpty())
        sub->setId(newId());
    if (sub->streak() < 0)
        sub->setStreak(0);
    if (sub->bestStreak() < 0)
        sub->setBestStreak(sub->streak());
    if (sub->createdAt() <= 0)
        sub->setCreatedAt(static_cast<double>(QDateTime::currentMSecsSinceEpoch()));
    for (auto* child : sub->childrenList())
        ensureNestedFields(child);
}

void TaskListModel::ensureTaskFields(TaskData* t) {
    if (!t)
        return;
    if (t->streak() < 0)
        t->setStreak(0);
    if (t->bestStreak() < 0)
        t->setBestStreak(0);
    if (t->createdAt() <= 0)
        t->setCreatedAt(static_cast<double>(QDateTime::currentMSecsSinceEpoch()));
    for (auto* sub : t->subtaskList())
        ensureSubtaskFields(sub);
}

// ── Filtering ──

bool TaskListModel::matchesFilter(const TaskData* task) const {
    if (!task)
        return false;
    if (m_statusFilter == u"active"_s && task->done())
        return false;
    if (m_statusFilter == u"done"_s && !task->done())
        return false;
    const QString cat = m_categoryFilter.toLower();
    if (cat != u"all"_s && task->category().toLower() != cat)
        return false;
    const QString q = m_searchQuery.trimmed().toLower();
    if (!q.isEmpty()) {
        bool match = task->title().toLower().contains(q);
        if (!match) {
            for (const auto* s : task->subtaskList()) {
                if (s->title().toLower().contains(q)) {
                    match = true;
                    break;
                }
                for (const auto* c : s->childrenList()) {
                    if (c->title().toLower().contains(q)) {
                        match = true;
                        break;
                    }
                }
                if (match)
                    break;
            }
        }
        if (!match)
            return false;
    }
    return true;
}

void TaskListModel::rebuildFiltered() {
    if (m_categoryFilter != u"all"_s) {
        bool stillThere = false;
        for (const auto* t : m_tasks) {
            if (t->category().toLower() == m_categoryFilter.toLower()) {
                stillThere = true;
                break;
            }
        }
        if (!stillThere) {
            m_categoryFilter = u"all"_s;
            emit categoryFilterChanged();
        }
    }

    QList<TaskData*> active;
    QList<TaskData*> done;
    for (auto* t : m_tasks) {
        if (!matchesFilter(t))
            continue;
        (t->done() ? done : active).append(t);
    }
    active.append(done);

    beginResetModel();
    m_filtered = active;
    endResetModel();
    emit filteredChanged();
}

// ── Persistence ──

QJsonArray TaskListModel::serialize(const QList<TaskData*>& tasks) {
    QJsonArray arr;
    for (const auto* t : tasks)
        arr << t->toJson();
    return arr;
}

void TaskListModel::replaceTasks(QList<TaskData*> tasks) {
    for (auto* t : m_tasks)
        t->deleteLater();
    m_tasks = std::move(tasks);
    rebuildFiltered();
    emit tasksChanged();
}

void TaskListModel::load() {
    QFile file(m_filePath);
    if (!file.exists()) {
        if (m_habitMode)
            applyHabitDayRollover();
        m_loaded = true;
        emit loadedChanged();
        armRolloverTimer();
        saveNow();
        return;
    }
    if (!file.open(QIODevice::ReadOnly)) {
        emit errorOccurred(u"Tasks file was unreadable"_s, u"Could not open %1"_s.arg(m_filePath), u"error"_s);
        m_loaded = true;
        emit loadedChanged();
        armRolloverTimer();
        return;
    }
    const QByteArray data = file.readAll();
    file.close();
    m_lastLoadedText = QString::fromUtf8(data);

    QJsonParseError err{};
    const QJsonDocument doc = QJsonDocument::fromJson(data, &err);
    QJsonArray arr;
    bool corrupt = false;
    if (err.error != QJsonParseError::NoError)
        corrupt = true;
    else if (doc.isArray())
        arr = doc.array();
    else if (doc.isObject())
        arr = doc.object()[u"habits"_s].toArray();
    else
        corrupt = true;

    if (corrupt) {
        backupCorrupt();
        QList<TaskData*> empty;
        replaceTasks(empty);
        m_loaded = true;
        emit loadedChanged();
        armRolloverTimer();
        scheduleSave();
        return;
    }

    bool migrated = false;
    QList<TaskData*> tasks;
    tasks.reserve(arr.size());
    for (int i = 0; i < arr.size(); i++) {
        QJsonObject obj = arr.at(i).toObject();
        if (needsTaskMigration(obj))
            migrated = true;
        if (!obj.contains(u"todoId"_s))
            obj[u"todoId"_s] = obj[u"id"_s].toString().isEmpty() ? newId() : obj[u"id"_s].toString();
        TaskData* t = TaskData::fromJson(obj, this);
        // subtask ids are generated by ensureSubtaskFields when missing
        for (auto* sub : t->subtaskList()) {
            if (sub->id().isEmpty())
                migrated = true;
        }
        ensureTaskFields(t);
        syncDone(t);
        if (m_habitMode)
            updateStreaks(t);
        tasks << t;
    }
    for (auto* old : m_tasks)
        old->deleteLater();
    m_tasks = std::move(tasks);
    rebuildFiltered();
    emit tasksChanged();

    if (m_habitMode)
        applyHabitDayRollover();

    m_loaded = true;
    emit loadedChanged();
    armRolloverTimer();

    if (migrated)
        scheduleSave();
}

void TaskListModel::reload() {
    load();
}

void TaskListModel::onFileChanged() {
    if (!m_loaded || m_paused || m_saving || m_saveTimer.isActive())
        return;
    QFile file(m_filePath);
    if (!file.open(QIODevice::ReadOnly))
        return;
    const QString text = QString::fromUtf8(file.readAll());
    file.close();
    if (text == m_lastLoadedText)
        return;
    load();
}

void TaskListModel::scheduleSave() {
    if (!m_writesAllowed)
        return;
    m_saveTimer.start();
}

void TaskListModel::saveNow() {
    m_saveTimer.stop();
    if (!m_writesAllowed)
        return;
    const QByteArray bytes = QJsonDocument(serialize(m_tasks)).toJson(QJsonDocument::Indented);
    m_saving = true;
    QSaveFile file(m_filePath);
    if (!file.open(QIODevice::WriteOnly)) {
        m_saving = false;
        emit errorOccurred(u"Tasks file could not be saved"_s, file.errorString(), u"error"_s);
        return;
    }
    file.write(bytes);
    if (!file.commit()) {
        m_saving = false;
        emit errorOccurred(u"Tasks file could not be saved"_s, file.errorString(), u"error"_s);
        return;
    }
    m_lastLoadedText = QString::fromUtf8(bytes);
    m_saving = false;
}

void TaskListModel::backupCorrupt() {
    const QString stamp = QDateTime::currentDateTimeUtc().toString(u"yyyyMMdd'T'HHmmss'Z'"_s);
    QString backup = m_filePath + u".corrupt."_s + stamp;
    int suffix = 1;
    while (QFile::exists(backup)) {
        backup = m_filePath + u".corrupt."_s + stamp + u"."_s + QString::number(suffix++);
    }
    const QString title = m_habitMode ? u"Habits file was unreadable"_s : u"Tasks file was unreadable"_s;
    if (QFile::copy(m_filePath, backup)) {
        QFile::setPermissions(backup, QFileDevice::ReadOwner | QFileDevice::WriteOwner);
        emit errorOccurred(title, u"A copy is saved at %1"_s.arg(backup), u"warning"_s);
    } else {
        m_writesAllowed = false;
        emit errorOccurred(title, u"Could not back it up. Changes are paused."_s, u"error"_s);
    }
}

// ── Habit rollover ──

void TaskListModel::armRolloverTimer() {
    if (!m_habitMode || !m_loaded) {
        m_rolloverTimer.stop();
        return;
    }
    m_rolloverTimer.start(static_cast<int>(qMax<qint64>(1000, msUntilNextReset() + 250)));
}

bool TaskListModel::applyHabitDayRollover() {
    if (!m_habitMode)
        return false;
    const QString today = habitDate();
    const bool dayChanged = m_currentHabitDay != today;
    bool changed = false;

    for (auto* t : m_tasks) {
        ensureTaskFields(t);
        const bool completedToday = t->completionDates().contains(today);
        const bool oldDone = t->done();
        bool newDone = oldDone;

        if (dayChanged) {
            if (t->type() == u"avoid"_s) {
                newDone = !completedToday;
            } else if (!completedToday) {
                newDone = false;
                for (auto* s : t->subtaskList()) {
                    s->setDone(false);
                    for (auto* c : s->childrenList())
                        c->setDone(false);
                }
                changed = true;
            }
        }

        const int oldStreak = t->streak();
        const int oldBest = t->bestStreak();
        const QString oldLast = t->lastCompletedDate();
        if (newDone != oldDone)
            t->setDone(newDone);
        updateStreaks(t);
        if (t->streak() != oldStreak || t->bestStreak() != oldBest || t->lastCompletedDate() != oldLast
                || newDone != oldDone)
            changed = true;
    }

    const bool dayChangedFlag = m_currentHabitDay != today;
    m_currentHabitDay = today;
    if (dayChangedFlag)
        emit currentHabitDayChanged();

    if (changed) {
        rebuildFiltered();
        emit tasksChanged();
        emit habitDayRolledOver();
        scheduleSave();
    }
    return changed;
}

// ── Task CRUD ──

void TaskListModel::addTask(const QString& title, const QString& icon, const QString& type) {
    if (title.trimmed().isEmpty())
        return;
    const ParsedCapture parsed = parseCapturePrefix(title);
    if (parsed.title.isEmpty())
        return;

    const bool isAvoid = type == u"avoid"_s;
    auto* task = new TaskData(this);
    task->setTodoId(newId());
    task->setTitle(parsed.title);
    task->setDone(isAvoid);
    task->setType(isAvoid ? u"avoid"_s : u"build"_s);
    task->setIcon(icon);
    task->setCategory(parsed.category);
    task->setLink(parsed.link);
    task->setCreatedAt(static_cast<double>(QDateTime::currentMSecsSinceEpoch()));
    if (m_habitMode) {
        task->setStreak(isAvoid ? 1 : 0);
        task->setBestStreak(isAvoid ? 1 : 0);
        task->setLastCompletedDate(isAvoid ? habitDate() : QString());
    }

    m_tasks.prepend(task);
    rebuildFiltered();
    emit taskAdded(task->todoId());
    emit tasksChanged();
    scheduleSave();
}

void TaskListModel::toggleTask(const QString& todoId) {
    TaskData* task = taskById(todoId);
    if (!task)
        return;
    if (task->hasSubtasks())
        return;

    const bool newDone = !task->done();
    task->setDone(newDone);
    if (m_habitMode)
        applyHabitCompletion(task, newDone);
    rebuildFiltered();
    emit taskToggled(todoId, newDone);
    emit tasksChanged();
    scheduleSave();
}

void TaskListModel::renameTask(const QString& todoId, const QString& newTitle) {
    if (newTitle.trimmed().isEmpty())
        return;
    TaskData* task = taskById(todoId);
    if (!task)
        return;
    const ParsedCapture parsed = parseCapturePrefix(newTitle);
    if (parsed.title.isEmpty())
        return;
    task->setTitle(parsed.title);
    task->setCategory(parsed.category);
    task->setLink(parsed.link);
    rebuildFiltered();
    emit taskRenamed(todoId);
    emit tasksChanged();
    scheduleSave();
}

void TaskListModel::deleteTask(const QString& todoId) {
    const int idx = indexOfTask(todoId);
    if (idx < 0)
        return;
    auto* task = m_tasks.takeAt(idx);
    task->deleteLater();
    rebuildFiltered();
    emit taskDeleted(todoId);
    emit tasksChanged();
    scheduleSave();
}

void TaskListModel::moveTask(const QString& todoId, const QString& targetTodoId) {
    const int from = indexOfTask(todoId);
    const int to = indexOfTask(targetTodoId);
    if (from < 0 || to < 0 || from == to)
        return;
    auto* item = m_tasks.takeAt(from);
    m_tasks.insert(qBound(0, to, static_cast<int>(m_tasks.size())), item);
    rebuildFiltered();
    emit taskMoved(todoId);
    scheduleSave();
}

// ── Subtask CRUD ──

void TaskListModel::afterSubtaskChanged(TaskData* task, SubtaskData* sub) {
    recomputeSubtaskFromChildren(sub);
    syncDone(task);
    if (m_habitMode)
        applyHabitCompletion(task, task->done());
    rebuildFiltered();
    emit tasksChanged();
    scheduleSave();
}

void TaskListModel::addSubtask(const QString& todoId, const QString& title) {
    if (title.trimmed().isEmpty())
        return;
    TaskData* task = taskById(todoId);
    if (!task)
        return;
    const ParsedCapture parsed = parseCapturePrefix(title);
    if (parsed.title.isEmpty())
        return;

    auto* sub = new SubtaskData(task);
    sub->setId(newId());
    sub->setTitle(parsed.title);
    sub->setDone(false);
    sub->setCreatedAt(static_cast<double>(QDateTime::currentMSecsSinceEpoch()));
    sub->setLink(parsed.link);
    task->addSubtask(sub);
    afterSubtaskChanged(task, sub);
    emit subtaskAdded(todoId, sub->id());
}

void TaskListModel::toggleSubtask(const QString& todoId, const QString& subtaskId) {
    TaskData* task = taskById(todoId);
    SubtaskData* sub = findSubtask(task, subtaskId);
    if (!sub)
        return;
    if (sub->hasChildren())
        return;

    const bool newDone = !sub->done();
    sub->setDone(newDone);
    applySubtaskCompletion(sub, newDone);
    afterSubtaskChanged(task, sub);
    emit subtaskToggled(todoId, subtaskId, newDone);
}

void TaskListModel::renameSubtask(const QString& todoId, const QString& subtaskId, const QString& newTitle) {
    if (newTitle.trimmed().isEmpty())
        return;
    TaskData* task = taskById(todoId);
    SubtaskData* sub = findSubtask(task, subtaskId);
    if (!sub)
        return;
    const ParsedCapture parsed = parseCapturePrefix(newTitle);
    if (parsed.title.isEmpty())
        return;
    sub->setTitle(parsed.title);
    sub->setLink(parsed.link);
    afterSubtaskChanged(task, sub);
    emit subtaskRenamed(todoId, subtaskId);
}

void TaskListModel::deleteSubtask(const QString& todoId, const QString& subtaskId) {
    TaskData* task = taskById(todoId);
    if (!task)
        return;
    const auto& subs = task->subtaskList();
    for (int i = 0; i < subs.size(); i++) {
        if (subs.at(i)->id() == subtaskId) {
            task->removeSubtaskAt(i);
            afterSubtaskChanged(task, nullptr);
            emit subtaskDeleted(todoId, subtaskId);
            return;
        }
    }
}

// ── Nested CRUD ──

void TaskListModel::addNestedSubtask(const QString& todoId, const QString& subtaskId, const QString& title) {
    if (title.trimmed().isEmpty())
        return;
    TaskData* task = taskById(todoId);
    SubtaskData* sub = findSubtask(task, subtaskId);
    if (!sub)
        return;
    const ParsedCapture parsed = parseCapturePrefix(title);
    if (parsed.title.isEmpty())
        return;

    auto* nested = new SubtaskData(sub);
    nested->setId(newId());
    nested->setTitle(parsed.title);
    nested->setDone(false);
    nested->setCreatedAt(static_cast<double>(QDateTime::currentMSecsSinceEpoch()));
    nested->setLink(parsed.link);
    sub->addChild(nested);
    afterSubtaskChanged(task, sub);
    emit nestedSubtaskAdded(todoId, subtaskId, nested->id());
}

void TaskListModel::toggleNestedSubtask(
        const QString& todoId, const QString& subtaskId, const QString& nestedId) {
    TaskData* task = taskById(todoId);
    SubtaskData* sub = findSubtask(task, subtaskId);
    SubtaskData* nested = findNested(sub, nestedId);
    if (!nested)
        return;
    const bool newDone = !nested->done();
    nested->setDone(newDone);
    applySubtaskCompletion(nested, newDone);
    afterSubtaskChanged(task, sub);
    emit nestedSubtaskToggled(todoId, subtaskId, nestedId, newDone);
}

void TaskListModel::renameNestedSubtask(
        const QString& todoId, const QString& subtaskId, const QString& nestedId, const QString& newTitle) {
    if (newTitle.trimmed().isEmpty())
        return;
    TaskData* task = taskById(todoId);
    SubtaskData* sub = findSubtask(task, subtaskId);
    SubtaskData* nested = findNested(sub, nestedId);
    if (!nested)
        return;
    const ParsedCapture parsed = parseCapturePrefix(newTitle);
    if (parsed.title.isEmpty())
        return;
    nested->setTitle(parsed.title);
    nested->setLink(parsed.link);
    afterSubtaskChanged(task, sub);
    emit nestedSubtaskRenamed(todoId, subtaskId, nestedId);
}

void TaskListModel::deleteNestedSubtask(
        const QString& todoId, const QString& subtaskId, const QString& nestedId) {
    TaskData* task = taskById(todoId);
    SubtaskData* sub = findSubtask(task, subtaskId);
    if (!sub)
        return;
    auto& kids = sub->childrenList();
    for (int i = 0; i < kids.size(); i++) {
        if (kids.at(i)->id() == nestedId) {
            sub->removeChildAt(i);
            afterSubtaskChanged(task, sub);
            emit nestedSubtaskDeleted(todoId, subtaskId, nestedId);
            return;
        }
    }
}

} // namespace caelestia::shell::models
