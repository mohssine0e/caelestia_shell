import QtQuick
import QtTest
import "../../utils/scripts/notes.js" as Logic

TestCase {
    name: "NotesLogic"

    function test_aiHasContent() {
        compare(Logic.aiHasContent(false, "", 0), false);
        compare(Logic.aiHasContent(false, "", 2), true);
        compare(Logic.aiHasContent(false, "answer", 0), true);
        compare(Logic.aiHasContent(true, "", 0), true);
    }

    function test_groupSuggestions() {
        const suggestions = [
            { id: "a", action: "add" },
            { id: "n", action: "new_lesson" },
            { id: "a2", action: "add" },
            { id: "r", action: "remove" }
        ];
        const groups = Logic.groupSuggestions(suggestions);
        compare(groups.length, 3);
        compare(groups[0].action, "new_lesson");
        compare(groups[0].items.length, 1);
        compare(groups[1].action, "add");
        compare(groups[1].items.length, 2);
        compare(groups[2].action, "remove");
        compare(Logic.groupSuggestions([]).length, 0);
        compare(Logic.groupSuggestions(null).length, 0);
    }

    function test_buildSuggestionDiff() {
        const add = Logic.buildSuggestionDiff({ before: "", after: "+ new\nline" });
        compare(add.length, 2);
        compare(add[0].kind, "added");
        compare(add[1].text, "line");

        const remove = Logic.buildSuggestionDiff({ before: "old", after: "" });
        compare(remove.length, 1);
        compare(remove[0].kind, "removed");

        const replace = Logic.buildSuggestionDiff({ before: "a\nb\nc", after: "a\nB\nc" });
        compare(replace.length, 4);
        compare(replace[0].kind, "same");
        compare(replace[0].text, "a");
        compare(replace[1].kind, "removed");
        compare(replace[1].text, "b");
        compare(replace[2].kind, "added");
        compare(replace[2].text, "B");
        compare(replace[3].kind, "same");
        compare(replace[3].text, "c");
        // Replaced-only path when old line has no matching line in after.
        const simple = Logic.buildSuggestionDiff({ before: "old", after: "new" });
        compare(simple[0].kind, "removed");
        compare(simple[1].kind, "added");
    }
}
