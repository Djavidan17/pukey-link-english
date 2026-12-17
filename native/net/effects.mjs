import { readFileSync } from 'node:fs';
import assert from 'node:assert/strict';

const escape = text => text.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;');
const paragraphs = lines => lines.map(s => '<p>' + escape(s).replace(/\*\*(.+?)\*\*/g, '<strong>$1</strong>') + '</p>').join('');
const kinds = new Map([['改动','change'], ['多人','adapt'], ['一致','same'], ['未纳入','absent']]);

// This guide uses one five-column table per category. Its final source links
// are for development only and must never be copied into the player package.
export function renderEffects(markdown, rules) {
  const sections = markdown.trim().split(/^## /m).map(s => s.split(/\r?\n/).map(l => l.trim()).filter(Boolean));
  assert.equal(sections.length, 6, '效果对照应包含引言、四个分类与结算说明');
  const [heading, meta, ...intro] = sections.shift();
  const [notesTitle, ...notes] = sections.pop();
  assert.match(notes.at(-1), /^\[联机参数\]/);
  notes.pop();

  const cards = Object.values(rules.cards);
  const expected = [
    rules.partyRulePool.map(id => rules.femmeRules[id]),
    cards.filter(c => c.target !== 'passive'),
    cards.filter(c => c.target === 'passive')
  ];
  let groups = '', count = 0;
  const tables = sections.map(([label, description, ...lines], i) => {
    const match = label.match(/^(.+)（(\d+)）$/);
    assert.ok(match, '对照表缺少分类数量 ' + label);
    const title = escape(match[1]);
    const [headers, divider, ...rows] = lines.map(line => {
      assert.match(line, /^\|.+\|$/);
      const cells = line.slice(1, -1).split('|').map(s => s.trim());
      assert.ok(cells.length === 5 && cells.every(Boolean), '对照表列数或内容有误 ' + line);
      return cells;
    });
    assert.ok(divider.every(s => s === '---'));
    assert.equal(rows.length, Number(match[2]), label);
    const names = rows.map(row => row[0].split('<br>')[0]);
    if (expected[i]) assert.deepEqual(names.sort(), expected[i].map(item => item.name).sort(), label + ' 与规则清单不一致');
    count += rows.length;
    groups += '<option value="g' + i + '">' + title + '</option>';
    const body = rows.map(([first, tag, ...cols]) => {
      const [name, ...info] = first.split('<br>');
      if (i === 1) {
        const [id, card] = Object.entries(rules.cards).find(([, c]) => c.name === name);
        const gate = card.gate.map(n => n < 0 ? 'H−' + Math.abs(n) : n).join(' / ');
        const drink = Object.values(rules.drinks).find(d => d.card === id);
        assert.deepEqual(info, [gate, drink?.name ?? '基础抽牌'], name + ' 的门槛或来源不一致');
      }
      const verdict = tag.match(/^\*\*(.+)\*\*$/)?.[1];
      const kind = kinds.get(verdict);
      assert.ok(kind && (kind === 'absent') === (i === 3), name + ' 的结论或分类有误');
      const detail = info.length ? '<small>' + info.map(escape).join('<br>') + '</small>' : '';
      return '<tr data-kind="' + kind + '"><th scope="row">' + escape(name) + detail +
        '</th><td><span class="' + kind + '">' + verdict + '</span></td>' +
        cols.map(s => '<td>' + escape(s) + '</td>').join('') + '</tr>';
    });
    return '<section class="list" id="g' + i + '"><h2>' + title + ' <b>' + rows.length +
      '</b></h2>' + paragraphs([description]) + '<div class="scroll"><table><thead><tr>' +
      headers.map(s => '<th>' + escape(s) + '</th>').join('') + '</tr></thead><tbody>' +
      body.join('') + '</tbody></table></div></section>';
  }).join('');
  const data = { title: escape(heading.replace(/^# /, '')), meta: escape(meta), intro: paragraphs(intro),
    groups, count, tables, notesTitle: escape(notesTitle), notes: paragraphs(notes) };
  return readFileSync(new URL('effects.template.html', import.meta.url), 'utf8')
    .replace(/\{\{(\w+)\}\}/g, (_, key) => data[key]);
}
