import test from "node:test";
import assert from "node:assert/strict";
import { calculate } from "../shared/calculator.js";
import { advanceTimer, defaults, insideRoundedRect, timerAction, validateStore } from "../shared/model.js";
import { reminderOccurrence } from "../shared/reminders.js";
import { emptyPocket, reduce } from "../shared/actions.js";
test("calculator precedence, parentheses, percent, power", () => {
  assert.equal(calculate("2+3*4"), "14"); assert.equal(calculate("(2+3)*4"), "20");
  assert.equal(calculate("50%*200"), "100"); assert.equal(calculate("2^3^2"), "512"); assert.equal(calculate("-3+1"), "-2"); assert.equal(calculate("0.1+0.2"), "0.3");
  assert.throws(() => calculate("1/0")); assert.throws(() => calculate("(1+2")); assert.throws(() => calculate("alert(1)"));
});
test("timer runs, completes, and moves to break", () => {
  const s = defaults(); timerAction(s, "toggle", 0); assert.equal(s.timer.running, true);
  assert.equal(advanceTimer(s, 25 * 60000 - 1), false); assert.equal(advanceTimer(s, 25 * 60000), true);
  assert.equal(s.timer.phase, "break"); assert.equal(s.timer.completed, 1);
});
test("backup validation round-trips and rejects junk", () => {
  const s = defaults(); s.notes.push({ id: "a", title: "t", body: "b", pinned: true, checklist: false, updatedAt: 1, sticky: { x: 10, y: 20, width: 260, height: 240 } });
  assert.deepEqual(validateStore(JSON.parse(JSON.stringify(s))), s);
  assert.throws(() => validateStore({ version: 2 })); assert.throws(() => validateStore({ ...s, notes: [{ id: 1 }] }));
});
test("rounded-rect hit test excludes transparent corners", () => {
  const r = { x: 0, y: 0, width: 200, height: 40, radius: 20 };
  assert.equal(insideRoundedRect(100, 20, r), true); assert.equal(insideRoundedRect(1, 1, r), false); assert.equal(insideRoundedRect(300, 20, r), false);
});

test("recurring reminders respect start date, selected weekdays and last delivery", () => {
  const at = (day: number, hour: number, minute = 0) => +new Date(2026, 11, day, hour, minute);
  const task = {
    id: "test-task", text: "Water plants", done: false, priority: "medium" as const, due: "",
    reminderAt: "2026-12-07T09:30", reminderDays: [1, 3], createdAt: 1, notified: false,
  };
  assert.equal(reminderOccurrence(task, at(7, 9, 29)), null);
  assert.equal(reminderOccurrence(task, at(7, 9, 30)), at(7, 9, 30));
  const delivered = { ...task, reminderLastAt: at(7, 9, 30) };
  assert.equal(reminderOccurrence(delivered, at(8, 14)), null);
  assert.equal(reminderOccurrence(delivered, at(9, 9, 30)), at(9, 9, 30));
  assert.equal(reminderOccurrence(delivered, at(15, 10)), at(14, 9, 30));
  assert.equal(reminderOccurrence({ ...delivered, done: true }, at(16, 10)), null);
  assert.equal(reminderOccurrence({ ...task, reminderDays: [], notified: true }, at(9, 11)), null);

  const store = defaults();
  store.tasks = [delivered];
  assert.deepEqual(validateStore(JSON.parse(JSON.stringify(store))).tasks, [delivered]);
  const pocket = { ...emptyPocket(), tasks: [delivered] };
  const edited = reduce(pocket, { type: "task-save", task: { id: task.id, text: "Water the plants" } }, at(8, 14), () => "new-task").tasks[0];
  assert.deepEqual(edited.reminderDays, [1, 3]);
  assert.equal(edited.reminderLastAt, delivered.reminderLastAt);
});
