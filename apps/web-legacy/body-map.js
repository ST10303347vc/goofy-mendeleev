// Original bilateral SVG anatomy. Each muscle uses the same key as the workout log.
(() => {
    const labels = {
        chest: 'Chest', shoulders: 'Shoulders', biceps: 'Biceps', triceps: 'Triceps',
        forearms: 'Forearms', back: 'Back', core: 'Core', glutes: 'Glutes',
        quads: 'Quads', hamstrings: 'Hamstrings', calves: 'Calves',
    };

    // Half the silhouette, from the nape around the hand and foot to the crotch.
    // Reflecting it around x=80 keeps bilateral structures aligned in both views.
    const halfOutline = `M80 34 L72 34 Q73 43 68 47 Q64 50 53 53
        C45 54 40 58 38 66 Q36 73 37 79 Q33 88 32 100
        Q31 108 28 114 Q24 119 22 130 L18 148
        Q16 152 13 155 Q10 159 9 164 Q9 166 11 165 L15 160
        L10 170 Q9 173 11 173 L16 166 L12 175 Q12 178 14 176
        L19 168 L16 175 Q16 178 18 175 L23 167 Q25 163 25 157
        L25 151 Q28 142 33 136 Q38 129 39 121 L41 115
        Q47 104 49 94 L51 85 Q51 98 55 106 Q59 117 57 128
        Q55 136 55 143 Q51 155 52 169 Q51 185 54 199
        Q56 210 55 218 Q53 227 55 237 Q53 248 55 259
        Q57 271 58 281 L59 296 Q58 301 55 305
        Q52 308 49 310 Q46 314 49 315 Q55 318 63 315
        Q67 315 68 311 L67 301 Q67 289 69 276
        Q73 260 72 248 Q71 239 71 231 Q73 220 73 209
        Q75 195 77 183 Q78 176 80 173`;
    const head = `M80 6 C72 6 67.4 10.3 67.4 18.8 L68 24
        Q65.8 22.8 66.7 27.1 Q67.1 30.7 69.1 30.7
        Q70 35.3 73.3 37.8 L77.2 41 Q80 42.6 82.8 41 L86.7 37.8
        Q90 35.3 90.9 30.7 Q92.9 30.7 93.3 27.1 Q94.2 22.8 92 24
        L92.6 18.8 C92.6 10.3 88 6 80 6Z`;

    const front = {
        name: 'Front',
        head,
        muscles: {
            shoulders: `M51.9 54.7 C44.6 55.6 40.3 60.6 38.9 67.9
                Q37.8 73.5 38.7 78.3 Q43.8 76.2 47.9 71.4 Q51.7 66.4 56.2 63.8 Q57.1 58.8 51.9 54.7Z`,
            chest: `M55.8 58.5 Q65.6 53.8 77.8 59.8 Q79.1 66.8 78.5 75.2
                Q77.9 81.9 73.6 83.4 Q62.3 85.5 52.2 77.7 Q49.5 76.2 49.6 72.7 Q53.9 68.4 56.9 64.3Z`,
            biceps: `M47.6 76.3 Q48.8 85.9 45.5 96.2 Q42.7 104.7 35.8 110.5
                Q34.6 106.5 35.4 101.8 Q34.3 94.2 37.8 85.9 Q41.2 80.3 47.6 76.3Z`,
            forearms: `M32.5 112.5 Q36.1 114.6 36.3 119.7 Q35 128 29.5 135.9
                L23.2 147 Q23.8 138.7 26.6 130.3 Q26.2 121.7 32.5 112.5Z
                M28.7 114.8 Q29.2 119.4 25 128.1 L20 147.8 Q20.9 126.2 26 118.2Z`,
            core: `M71.1 85.9 Q75.4 84.5 78.8 84.2 L78.8 92.5 Q73.4 93.1 68.8 91.6Z
                M68.9 94 Q73.4 95.2 78.8 94.9 L78.8 103.1 Q73.2 104.4 68.3 101.5Z
                M68.4 104.4 Q72.6 106.4 78.8 105.7 L78.8 114 Q73 115 69.4 112.4Z
                M69.5 115.1 Q74.2 117.4 78.8 116.9 L79 135.7 Q72.5 130.7 70.6 122.1Z
                M53.8 84.1 L66.6 88.4 L64.5 95.6 L56.9 91.8Z
                M55.7 95 L65.4 99.2 Q66.6 110.6 67.4 116.5 L72.9 130.3
                Q64.9 124.2 59.1 116.9 Q59.2 106.6 55.7 95Z`,
            quads: `M57 143.9 Q58.3 152.2 61.1 162.2 Q66.3 177.5 65.2 193.6
                Q64.7 206.3 60.3 216.5 Q55.8 207.3 54.6 195.7 Q52 172.6 54.7 155.6Z
                M58.9 146.4 Q69.2 156.7 72.2 169.5 Q74.2 180.7 68.3 198.3
                Q68.6 179.8 63.4 163.8Z
                M73.2 187.7 Q73.7 200.4 71.1 212.9 Q70.3 217.6 65.3 220.9
                Q62.8 218.2 64.4 213.2 Q66.9 204.3 73.2 187.7Z`,
        },
        fibers: `M58.6 61.3 Q63.6 64.8 73.7 65.7 M54.4 71.1 Q63.5 75.5 74.8 74.4
            M43.2 72.3 Q44.8 65.8 49.5 61.6 M44.4 83 Q43.2 94.2 37.8 102.4
            M57.8 160 Q56.3 177.2 60.6 194.3 M70.7 203.5 L66.1 215.8`,
        // Fine landmarks describe tendons, joints and the front of the shin.
        lines: `M69.6 23.4 Q72.2 21.9 75.8 23 M70.3 27.1 Q70.8 30.2 73.8 31.9
            M72.4 41.7 Q72 48.1 78.1 54.9 M72 47.1 Q65 51.8 54.8 53.8
            M78.3 57.5 Q72.1 54.3 68.6 54.8 M52.6 80 Q57.5 84.3 62.8 85.8
            M56.9 133.1 Q65.5 136 75.8 150.6 M59.2 138.6 Q69 147.7 73.4 161.8
            M33.9 113.1 L29.4 118.1 M23.2 149 L20.1 160
            M58.8 221.1 Q62.4 219.4 66.4 223.4 Q68.4 228.6 64.2 232.5 Q60 232.9 58.9 229.2
            M58.3 236.6 Q57 249.5 60.2 265.4 L62.3 290.6
            M67.6 234.6 Q68.8 249.7 65.4 271.6 L63.9 294.6 M59.7 299.3 Q62.3 300.3 65.2 299.2
            M55.7 309.5 L52.1 313.5 M59 310.8 L56.1 314.4`,
    };

    const back = {
        name: 'Back',
        head: `M80 6 C71.7 6 67.3 10.4 67.3 19.3 L67.9 23.2
            Q65.9 22.3 66.8 27.4 Q67.2 30.4 69 30.4 Q69.8 34.4 73.8 36.3
            Q80 39.3 86.2 36.3 Q90.2 34.4 91 30.4 Q92.8 30.4 93.2 27.4
            Q94.1 22.3 92.1 23.2 L92.7 19.3 C92.7 10.4 88.3 6 80 6Z`,
        muscles: {
            shoulders: `M52.6 55.2 Q55.1 58.4 57.5 61.3 Q53.5 70.6 47.4 74
                L38.8 78.3 Q37.2 63.3 46.8 57.5Z`,
            back: `M71.2 44.9 Q74.7 48 78.8 47.4 L78.8 87.7 Q73.9 80.4 70.7 71.5
                Q66.9 63.3 54.9 54 Q65 52.9 71.2 44.9Z
                M57.5 63.6 Q65.4 66.6 69.6 73.2 L75.6 84.6 Q68.7 82 61.4 78.7
                L50.7 78.3 Q56 72.5 57.5 63.6Z
                M51.9 81.2 Q61.7 79.8 69 85.5 Q74.4 89.1 77.5 92.1
                Q74.1 103.7 68.1 110.9 Q62.4 115.9 60.5 118.7 Q58.1 104.8 55.3 98.5Z
                M77.8 99.5 Q78.4 112.4 78 128 L74.6 144.5 Q72.1 139.7 71.3 131.3
                Q71.3 119.8 74.6 110.3Z`,
            triceps: `M47.7 76.4 Q49.8 81.9 47.2 92.2 Q44.6 101.3 37.6 110.8
                Q36.1 107.5 37 103.9 Q39.7 95.8 39.7 90.8 Q37.2 96.1 34 102.9
                Q32.9 93.1 37.3 83.7 Q40.7 79.5 47.7 76.4Z`,
            forearms: `M29.7 114.6 Q29.4 120.5 31.2 122.5 L21.1 147.6
                Q21.5 135.6 23.8 127.4 Q25 119.4 29.7 114.6Z
                M37 117.9 Q38.3 125.4 31.8 134.6 L24.5 147 Q26.5 136.9 31.9 125Z`,
            glutes: `M56.6 144 Q63.6 137.4 71.4 140.4 Q75.8 146.1 78.4 151.3
                L78.4 165.9 Q75.8 170.9 70.1 170.4 Q58 169.1 53.8 162.2
                Q53.8 151.2 56.6 144Z`,
            hamstrings: `M54.4 166.8 Q58 170.2 63.1 172.2 Q65.3 183.8 63.9 193.7
                Q61.6 205.4 57.9 217.7 Q57.9 210.9 55.7 199.3 Q53 185.1 54.4 166.8Z
                M65.2 172.6 Q71.3 174.4 76.6 171.6 Q77.6 182.4 72.8 198.7
                Q70.2 207.1 69.4 217.9 Q67.6 205.2 64.2 200.9 Q68.4 184.6 65.2 172.6Z`,
            calves: `M58.1 232.8 Q61.1 233.2 62 238 Q63.7 246.7 61.8 259
                Q60.4 265 58.1 269 Q53.6 257.6 55.2 243.9 Q55.8 237.1 58.1 232.8Z
                M66.2 232.2 Q70.6 233.9 70.6 246.7 Q70.1 260.5 65.7 268.3
                L62.3 273.4 Q60.8 269.1 62.5 264.3 Q65.4 251.9 63.8 242.6 Q63.3 235.1 66.2 232.2Z`,
        },
        fibers: `M57.9 54.5 Q67.4 57.2 74.2 53.1 M70.1 63 Q74 65.5 76.7 74.8
            M54.5 85.1 Q61.7 87.4 67.4 95.4 M56.2 92 Q61.9 94.4 64 99
            M44.1 82.4 Q44.3 88.5 40.2 98.8 M56.6 155.8 Q59.9 149 66.5 147.6
            M58.2 175.7 Q61.1 191.5 58.8 201 M68.6 178.4 Q71.5 183.4 68.6 194.2
            M67.1 239 Q69.6 247.3 65.7 257.7`,
        lines: `M70.4 33.1 Q73.8 35.6 77.4 34.7 M76.3 41.1 L78.3 46
            M51.2 79.1 Q56.7 78.1 61.8 80.4 M72 111.5 Q68.6 119.6 68.9 131.6
            M58.2 129.5 Q65.3 132 71.2 136.5 M54 164 Q60.8 170.9 70.1 171.3
            M33.2 111.2 Q30.3 116.5 32.3 119.6 M23.4 149.6 L19.3 161.9
            M59.3 221.5 Q63.8 225.1 68.9 221.9 M57.4 230.3 Q61.5 227.5 66.2 230.1
            M59.2 271.2 Q61.6 284.2 61 298.4 M65.9 271.4 Q62.8 289.2 64.1 298.3
            M58 303 Q61.8 305.4 66 303.1`,
    };

    const classLabels = { 'warm-up': 'warm-up', practice: 'practice', power: 'power', working: 'working' };
    const shortDate = new Intl.DateTimeFormat('en-US', { month: 'short', day: 'numeric', year: 'numeric', timeZone: 'UTC' });
    const dateLabel = day => shortDate.format(new Date(day + 'T12:00:00Z'));
    const pluralSets = n => n === 1 ? 'set' : 'sets';

    function muscleEvidence(entries, catalog) {
        const result = Object.fromEntries(Object.keys(labels).map(key => [key, []]));
        for (const entry of entries) {
            const prescription = entry.prescription || [];
            const known = new Map(catalog);
            for (const move of prescription) {
                known.set(move.id, move);
                for (const alt of move.alternatives || []) known.set(alt.id, alt);
            }
            function add(groups, state, title, detail, counts = {}) {
                for (const group of new Set(groups || [])) {
                    result[group]?.push({ state, title, session: entry.title, detail, day: entry.day,
                        working: counts.working || 0, counts });
                }
            }
            if (entry.status === 'pending' || entry.status === 'skipped') {
                const skipped = entry.status === 'skipped';
                const state = skipped ? 'skipped' : 'planned';
                if (!prescription.length) add(entry.muscle_groups, state, entry.title, skipped ? 'Session skipped' : 'Planned activity');
                for (const move of prescription) add(move.muscle_groups, state, move.title, skipped ? 'Session skipped' : 'Planned exercise');
                continue;
            }
            if (entry.status !== 'completed') continue;

            const exercises = new Map();
            const loggedGroups = new Set();
            for (const set of entry.tracking?.sets || []) {
                if (!classLabels[set.set_class] || !(set.reps > 0 || set.seconds > 0)) continue;
                if (!exercises.has(set.exercise_id)) exercises.set(set.exercise_id, {});
                const counts = exercises.get(set.exercise_id);
                counts[set.set_class] = (counts[set.set_class] || 0) + 1;
            }
            for (const [id, counts] of exercises) {
                const move = known.get(id);
                if (!move) continue;
                const detail = Object.entries(counts).map(([key, n]) => n + ' ' + classLabels[key] + ' ' + pluralSets(n)).join(' · ');
                add(move.muscle_groups, 'worked', move.title, detail, counts);
                for (const group of move.muscle_groups || []) loggedGroups.add(group);
            }
            const skipped = new Set(entry.tracking?.skipped_exercises || []);
            for (const move of prescription) {
                if (skipped.has(move.id)) {
                    add(move.muscle_groups, 'skipped', move.title, 'Exercise marked skipped');
                    continue;
                }
                const ids = [move.id, ...(move.alternatives || []).map(alt => alt.id)];
                const count = ids.reduce((sum, id) => sum + (exercises.get(id)?.working || 0), 0);
                if (count >= move.sets) continue;
                const detail = count + ' of ' + move.sets + ' planned working sets logged';
                add(move.muscle_groups, count ? 'partial' : 'unlogged', move.title, detail);
            }
            if (!prescription.length) {
                // Older entries may only contain the original target list. A lift check-off
                // doesn't establish which of its individual exercises were actually done.
                const targets = (entry.muscle_groups || []).filter(group => !loggedGroups.has(group));
                const unconfirmed = exercises.size > 0 || skipped.size > 0 ||
                    (!entry.exercise_id && (entry.category === 'strength' || entry.slot === 'athlete-practice'));
                add(targets, unconfirmed ? 'unlogged' : 'worked', entry.title,
                    unconfirmed ? 'Session target · no matching set logged' : 'Activity logged · no individual sets recorded');
                for (const id of skipped) {
                    const move = known.get(id);
                    if (move) add(move.muscle_groups, 'skipped', move.title, 'Exercise marked skipped');
                }
            }
        }
        return result;
    }

    let nextMapId = 0;
    window.HealthBodyMap = {
        name: 'HealthBodyMap',
        muscleLabels: Object.freeze(labels),
        trainedGroups(entry, catalog) {
            return Object.entries(muscleEvidence([entry], catalog))
                .filter(([, records]) => records.some(record => record.state === 'worked'))
                .map(([key]) => key);
        },
        props: {
            worked: { type: Array, default: () => [] },
            skipped: { type: Array, default: () => [] },
            preview: { type: Array, default: () => [] },
            previewTitle: String,
            entries: Array,
            day: String,
            history: { type: Array, default: () => [] },
            exercises: { type: Array, default: () => [] },
        },
        data() {
            return { mapId: 'muscle-atlas-' + ++nextMapId, selected: '' };
        },
        computed: {
            views() { return [front, back]; },
            halfOutline() { return halfOutline; },
            labels() { return labels; },
            catalog() { return new Map(this.exercises.map(move => [move.id, move])); },
            evidence() { return muscleEvidence(this.entries || [], this.catalog); },
            groups() {
                const groups = Object.fromEntries(['worked', 'skipped', 'planned', 'partial', 'unlogged'].map(key => [key, []]));
                for (const [muscle, records] of Object.entries(this.evidence)) {
                    const states = new Set(records.map(record => record.state));
                    if (states.has('worked') && states.has('unlogged')) states.add('partial');
                    for (const state of states) groups[state].push(muscle);
                }
                if (!this.entries) {
                    groups.worked = this.worked;
                    groups.skipped = this.skipped;
                }
                return groups;
            },
            records() { return this.evidence[this.selected] || []; },
            selectionCount() {
                const totals = { working: 0, 'warm-up': 0, practice: 0, power: 0 };
                for (const record of this.records) {
                    for (const [key, count] of Object.entries(record.counts)) totals[key] += count;
                }
                const parts = [totals.working + ' recorded working ' + pluralSets(totals.working)];
                for (const key of ['warm-up', 'practice', 'power']) {
                    if (totals[key]) parts.push(totals[key] + ' ' + classLabels[key] + ' ' + pluralSets(totals[key]));
                }
                return parts.join(' · ');
            },
            selectionSource() {
                const logged = this.records.filter(record => record.state === 'worked');
                if (logged.length) {
                    const titles = [...new Set(logged.map(record => record.title))];
                    const extra = titles.length - 2;
                    const names = titles.slice(0, 2).join(', ') + (extra > 0 ? ' +' + extra + ' more' : '');
                    return (logged.some(record => Object.keys(record.counts).length) ? '' : 'Activity logged · ') + names;
                }
                const record = this.records[0];
                if (record) return record.title + ' · ' + record.detail;
                if (this.preview.includes(this.selected)) return (this.previewTitle || 'Activity preview') + ' · Preview target';
                return this.entries ? 'No matching activity in this view.' : this.muscleLabel(this.selected);
            },
            previousWork() {
                if (!this.selected || !this.day) return [];
                const past = this.history.filter(entry => entry.day < this.day && entry.status === 'completed' && entry.tracking?.sets?.length);
                const records = muscleEvidence(past, this.catalog)[this.selected].filter(record => record.working);
                const days = new Set([...new Set(records.map(record => record.day))].sort().reverse().slice(0, 3));
                return [...days].map(day => ({ day, records: records.filter(record => record.day === day) }));
            },
            legend() {
                return [
                    { key: 'worked', name: 'Trained', groups: this.groups.worked },
                    { key: 'skipped', name: 'Skipped', groups: this.groups.skipped },
                    { key: 'partial', name: 'Partial log', groups: this.groups.partial },
                    { key: 'unlogged', name: 'Unlogged', groups: this.groups.unlogged.filter(group => !this.groups.partial.includes(group)) },
                    { key: 'planned', name: 'Planned', groups: this.groups.planned },
                    { key: 'preview', name: 'Preview', groups: this.preview.filter(group => !this.groups.planned.includes(group)) },
                ].filter(item => item.groups.length || ['worked', 'skipped'].includes(item.key)).map(item => ({
                    ...item,
                    muscles: Object.keys(labels).filter(key => item.groups.includes(key)).map(key => labels[key]).join(', '),
                }));
            },
        },
        methods: {
            dateLabel,
            pluralSets,
            inspect(key) {
                this.selected = this.selected === key ? '' : key;
                this.$nextTick(() => {
                    const header = this.$refs.evidenceHeading;
                    if (header && matchMedia('(max-width: 740px)').matches &&
                            header.getBoundingClientRect().top > window.innerHeight - 100) {
                        header.scrollIntoView({ block: 'center' });
                    }
                });
            },
            clearSelection(event) {
                if (!this.selected) return;
                this.selected = '';
                event.preventDefault();
                event.stopPropagation();
            },
            isOutlined(key) {
                return this.preview.includes(key) || this.groups.planned.includes(key) || this.groups.unlogged.includes(key);
            },
            muscleLabel(key) {
                const status = this.legend.filter(item => item.groups.includes(key)).map(item => item.name);
                return labels[key] + ' · ' + (status.join(', ') || 'Unmarked');
            },
        },
        template: `
            <div class="muscle-atlas">
                <div class="atlas-plate">
                    <figure v-for="view in views" :key="view.name" class="atlas-projection">
                        <svg viewBox="0 0 160 324" class="atlas-figure" role="group" :aria-label="view.name + ' muscle map'">
                            <defs>
                                <pattern :id="mapId + '-' + view.name + '-hatch'" width="4.6" height="4.6"
                                         patternUnits="userSpaceOnUse" patternTransform="rotate(32)">
                                    <path d="M0 0V4.6" class="atlas-hatch-line"/>
                                </pattern>
                                <mask v-if="view.muscles[selected]" :id="mapId + '-' + view.name + '-selection-mask'"
                                      maskUnits="userSpaceOnUse" x="0" y="0" width="160" height="324">
                                    <rect width="160" height="324" fill="white"/>
                                    <path v-for="side in [0, 1]" :key="side" :d="view.muscles[selected]" fill="black"
                                          stroke="black" stroke-width="2" :transform="side ? 'translate(160) scale(-1 1)' : ''"/>
                                </mask>
                            </defs>
                            <g>
                                <g v-for="side in [0, 1]" :key="side" :transform="side ? 'translate(160) scale(-1 1)' : ''">
                                    <path :d="halfOutline + 'Z'" class="atlas-skin"/>
                                    <path :d="halfOutline" class="atlas-edge"/>
                                </g>
                                <path :d="view.head" class="atlas-head"/>
                                <g v-for="(shape, key) in view.muscles" :key="key" class="atlas-region"
                                    role="button" tabindex="0" :aria-label="muscleLabel(key)" :aria-pressed="selected === key"
                                    :aria-controls="mapId + '-detail'" :data-muscle="key" @click="inspect(key)"
                                    @keydown.enter.prevent="inspect(key)" @keydown.space.prevent="inspect(key)"
                                    @keydown.esc="clearSelection">
                                    <title>{{ muscleLabel(key) }}</title>
                                    <g v-for="side in [0, 1]" :key="side" :transform="side ? 'translate(160) scale(-1 1)' : ''">
                                        <path :d="shape" class="atlas-muscle"
                                              :class="{ 'atlas-is-worked': groups.worked.includes(key), 'atlas-is-planned': groups.planned.includes(key), 'atlas-is-skipped': groups.skipped.includes(key) }"/>
                                        <path v-if="groups.skipped.includes(key)" :d="shape" class="atlas-skipped-hatch" :fill="'url(#' + mapId + '-' + view.name + '-hatch)'"/>
                                        <path v-if="isOutlined(key)" :d="shape" class="atlas-preview-outline"
                                              :class="{ 'atlas-planned-outline': groups.planned.includes(key),
                                                        'atlas-unlogged-outline': groups.unlogged.includes(key) && !groups.planned.includes(key) && !preview.includes(key) }"/>
                                        <path v-if="groups.partial.includes(key)" :d="shape" class="atlas-partial-outline"/>
                                    </g>
                                </g>
                                <path v-for="side in [0, 1]" :key="'fibers' + side" :d="view.fibers" class="atlas-fibers"
                                      :transform="side ? 'translate(160) scale(-1 1)' : ''"/>
                                <path v-for="side in [0, 1]" :key="'lines' + side" :d="view.lines" class="atlas-detail"
                                      :transform="side ? 'translate(160) scale(-1 1)' : ''"/>
                                <g v-if="view.muscles[selected]" aria-hidden="true" pointer-events="none"
                                   :mask="'url(#' + mapId + '-' + view.name + '-selection-mask)'">
                                    <path v-for="side in [0, 1]" :key="side" :d="view.muscles[selected]"
                                          fill="none" class="atlas-selected-outline" :data-selected-muscle="selected"
                                          :transform="side ? 'translate(160) scale(-1 1)' : ''"/>
                                </g>
                            </g>
                        </svg>
                        <figcaption>{{ view.name }}</figcaption>
                    </figure>
                </div>
                <div :id="mapId + '-detail'">
                    <section v-if="selected" :key="selected" class="atlas-evidence atlas-selection-summary">
                      <div aria-live="polite" aria-atomic="true">
                        <header ref="evidenceHeading"><h3>{{ labels[selected] }}</h3><time v-if="day" :datetime="day">{{ dateLabel(day) }}</time></header>
                        <p v-if="entries" class="atlas-evidence-count">{{ selectionCount }}</p>
                        <p class="atlas-evidence-sources">{{ selectionSource }}</p>
                      </div>
                      <details v-if="records.length || preview.includes(selected)" class="atlas-session-detail">
                        <summary>Session evidence</summary>
                        <ul>
                            <li v-for="(record, index) in records" :key="index">
                                <span>{{ record.title }}<small v-if="record.session && record.session !== record.title"> · {{ record.session }}</small></span>
                                <span>{{ record.detail }}</span>
                            </li>
                            <li v-if="preview.includes(selected) && !groups.planned.includes(selected)">
                                <span>{{ previewTitle || 'Activity preview' }}</span><span>Preview target</span>
                            </li>
                        </ul>
                      </details>
                        <details v-if="previousWork.length" class="atlas-earlier">
                            <summary>Earlier working sets</summary>
                            <div v-for="earlier in previousWork" :key="earlier.day">
                                <time :datetime="earlier.day">{{ dateLabel(earlier.day) }}</time>
                                <ul><li v-for="(record, index) in earlier.records" :key="index">
                                    <span>{{ record.title }}</span><span>{{ record.working }} working {{ pluralSets(record.working) }}</span>
                                </li></ul>
                            </div>
                        </details>
                    </section>
                </div>
                <dl class="atlas-legend">
                    <div v-for="item in legend" :key="item.key" class="atlas-legend-row">
                        <dt><i class="atlas-swatch" :class="'atlas-swatch-' + item.key" aria-hidden="true"></i>{{ item.name }}</dt>
                        <dd>{{ item.muscles || 'None' }}</dd>
                    </div>
                </dl>
                <div class="atlas-inspector">
                    <label>Tap or select a muscle
                        <select v-model="selected" :aria-controls="mapId + '-detail'"><option value="">Choose a muscle</option>
                            <option v-for="(name, key) in labels" :key="key" :value="key">{{ name }}</option>
                        </select>
                    </label>
                </div>
            </div>`,
    };
})();
