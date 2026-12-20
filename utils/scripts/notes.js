.pragma library

function aiHasContent(askInputOpen, answer, suggestionCount) {
    return !!(askInputOpen || (answer && String(answer).length > 0) || suggestionCount > 0);
}

function groupSuggestions(suggestions) {
    var list = Array.isArray(suggestions) ? suggestions : [];
    var actions = ["new_lesson", "add", "replace", "remove"];
    var groups = [];
    for (var i = 0; i < actions.length; i++) {
        var action = actions[i];
        var items = [];
        for (var j = 0; j < list.length; j++) {
            if (list[j] && list[j].action === action)
                items.push(list[j]);
        }
        if (items.length > 0)
            groups.push({ action: action, items: items });
    }
    return groups;
}

function buildSuggestionDiff(proposal) {
    var before = String((proposal && proposal.before) || "");
    var after = String((proposal && proposal.after) || "");
    if (!before && !after)
        return [];
    var beforeLines = before ? before.replace(/\r/g, "").split("\n") : [];
    var afterLines = after ? after.replace(/\r/g, "").split("\n") : [];
    if (!beforeLines.length) {
        return afterLines.map(function (text) {
            return { kind: "added", text: text };
        });
    }
    if (!afterLines.length) {
        return beforeLines.map(function (text) {
            return { kind: "removed", text: text };
        });
    }
    var n = beforeLines.length;
    var m = afterLines.length;
    if (n * m > 40000) {
        var fallback = beforeLines.map(function (text) {
            return { kind: "removed", text: text };
        });
        for (var k = 0; k < afterLines.length; k++)
            fallback.push({ kind: "added", text: afterLines[k] });
        return fallback;
    }
    var dp = [];
    for (var i = 0; i <= n; i++)
        dp.push(new Array(m + 1).fill(0));
    for (var a = n - 1; a >= 0; a--) {
        for (var b = m - 1; b >= 0; b--)
            dp[a][b] = beforeLines[a] === afterLines[b]
                ? dp[a + 1][b + 1] + 1
                : Math.max(dp[a + 1][b], dp[a][b + 1]);
    }
    var out = [];
    i = 0;
    var j = 0;
    while (i < n && j < m) {
        if (beforeLines[i] === afterLines[j]) {
            out.push({ kind: "same", text: beforeLines[i] });
            i++;
            j++;
        } else if (dp[i + 1][j] >= dp[i][j + 1]) {
            out.push({ kind: "removed", text: beforeLines[i] });
            i++;
        } else {
            out.push({ kind: "added", text: afterLines[j] });
            j++;
        }
    }
    while (i < n)
        out.push({ kind: "removed", text: beforeLines[i++] });
    while (j < m)
        out.push({ kind: "added", text: afterLines[j++] });
    return out;
}
