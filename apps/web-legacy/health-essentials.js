(() => {
    const number = new Intl.NumberFormat('en-US', { maximumFractionDigits: 3 });
    const shortDate = new Intl.DateTimeFormat('en-US', { weekday: 'short', month: 'short', day: 'numeric', timeZone: 'UTC' });
    const reminders = [
        { slot: 'morning-water', label: 'Morning salt water', icon: 'ph-sun-horizon' },
        { slot: 'creatine', label: 'Creatine + water', icon: 'ph-flask' },
    ];

    window.HealthEssentials = {
        props: ['day', 'today', 'water', 'dailyBasics', 'busy', 'waterBusy', 'save', 'logWater', 'athletePlan', 'planBlocks'],
        data() { return { pendingSlot: null, error: '', powerEditing: false, powerGrams: '' }; },
        watch: { day() { this.error = ''; this.powerEditing = false; } },
        computed: {
            isToday() { return Boolean(this.day) && this.day === this.today; },
            dateLabel() {
                if (this.isToday) return 'Today';
                const date = Date.parse(this.day + 'T00:00:00Z');
                return Number.isFinite(date) ? shortDate.format(date) : '';
            },
            record() { return this.dailyBasics?.[this.day]; },
            liveWater() { return this.isToday && this.water?.date === this.today ? this.water : null; },
            amount() { return this.isToday ? this.liveWater?.total_ml : this.record?.water_ml; },
            waterValue() {
                if (!Number.isFinite(this.amount)) return null;
                return this.amount >= 1000
                    ? { value: number.format(this.amount / 1000), unit: 'L' }
                    : { value: number.format(this.amount), unit: 'mL' };
            },
            atLimit() { return this.liveWater?.next_tier === null; },
            reminders() {
                const routine = this.athletePlan ? [
                    { slot: 'first-spring', label: 'First Spring', icon: 'ph-sun-horizon', note: 'Plain water before morning movement. Log its volume under Water.' },
                    { slot: 'creatine', label: 'Power', icon: 'ph-flask', note: 'Creatine monohydrate · planned 3 g with breakfast.' },
                    { slot: 'afterglow', label: 'Afterglow', icon: 'ph-drop', note: 'Plain water and a normal meal after boxing or a hard lift.' }
                ].filter(item => item.slot !== 'afterglow' || this.record?.reminders?.afterglow ||
                    (this.isToday && this.planBlocks?.some(block => block.slot === 'afterglow'))) : reminders;
                return routine.map(reminder => {
                    const status = this.record?.reminders?.[reminder.slot];
                    const done = status === 'completed';
                    const display = done ? 'Checked in' : status === 'skipped' ? 'Skipped' : this.isToday ? 'Check in' : 'No entry';
                    return { ...reminder, done, display };
                });
            },
        },
        methods: {
            async toggle(reminder) {
                if (!this.isToday || this.pendingSlot || this.busy) return;
                const day = this.day;
                this.pendingSlot = reminder.slot;
                this.error = '';
                try {
                    await this.save(day, reminder.slot, reminder.done ? 'undo' : 'complete');
                } catch (error) {
                    if (this.day === day) this.error = error?.message || 'Could not save this check-in. Try again.';
                } finally {
                    this.pendingSlot = null;
                }
            },
            editPower() {
                this.error = '';
                this.powerGrams = this.record?.creatine_grams ?? '';
                this.powerEditing = true;
            },
            async savePower(undo = false) {
                if (!this.isToday || this.pendingSlot || this.busy) return;
                this.pendingSlot = 'creatine';
                this.error = '';
                try {
                    await this.save(this.day, 'creatine', undo ? 'undo' : 'complete',
                        undo ? null : { creatine_grams: Number(this.powerGrams) });
                    this.powerEditing = false;
                } catch (error) { this.error = error.message; }
                finally { this.pendingSlot = null; }
            },
        },
        template: `
            <section class="daily-essentials" aria-label="Daily essentials">
                <header class="daily-essentials__header">
                    <h2>Daily essentials</h2>
                    <span>{{ dateLabel }}</span>
                </header>
                <div class="daily-essentials__grid">
                    <div class="daily-essentials__water">
                        <div class="daily-essentials__water-reading">
                            <span class="daily-essentials__label"><i class="ph-light ph-drop" aria-hidden="true"></i>Daily water</span>
                            <p v-if="waterValue" class="daily-essentials__amount" aria-live="polite">{{ waterValue.value }} <small>{{ waterValue.unit }}</small></p>
                            <p v-else class="daily-essentials__missing">{{ isToday ? 'Loading…' : 'No entry' }}</p>
                        </div>
                        <button v-if="isToday" type="button" class="daily-essentials__add"
                                :disabled="!liveWater || waterBusy || atLimit"
                                :aria-label="atLimit ? 'Water tap limit reached' : 'Log ' + (liveWater?.step_ml ?? 150) + ' mL of water'"
                                @click="logWater()">
                            <i v-if="!atLimit" class="ph-light ph-plus" aria-hidden="true"></i>
                            {{ atLimit ? 'Tap limit reached' : (liveWater?.step_ml ?? 150) + ' mL' }}
                        </button>
                    </div>
                    <div v-for="item in reminders" :key="item.slot" class="daily-essentials__reminder">
                        <template v-if="athletePlan && item.slot === 'creatine'">
                            <span class="daily-essentials__label"><i class="ph-light ph-flask" aria-hidden="true"></i>Power</span>
                            <p class="daily-essentials__note">{{ item.note }}</p>
                            <form v-if="powerEditing" class="daily-essentials__power" @submit.prevent="savePower()">
                                <label>Actual grams <input v-model="powerGrams" type="number" min="0.01" max="100" step="0.01" required></label>
                                <button type="submit" :disabled="busy || !!pendingSlot">Save</button>
                                <button type="button" @click="powerEditing = false">Cancel</button>
                            </form>
                            <template v-else>
                                <p v-if="record?.creatine_grams != null" class="daily-essentials__state">{{ record.creatine_grams }} g logged</p>
                                <p v-else-if="item.done || !isToday" class="daily-essentials__state">{{ item.done ? 'Checked in · grams unknown' : 'No entry' }}</p>
                                <button v-if="isToday" type="button" class="daily-essentials__power-button" :disabled="busy" @click="editPower">{{ item.done ? 'Edit grams' : 'Log Power' }}</button>
                                <button v-if="isToday && item.done" type="button" class="daily-essentials__power-button" :disabled="busy" @click="savePower(true)">Undo</button>
                            </template>
                        </template>
                        <template v-else>
                        <component :is="isToday ? 'button' : 'div'" class="daily-essentials__check"
                            :type="isToday ? 'button' : null" :class="{ 'is-done': item.done }"
                            :disabled="isToday ? !!busy || !!pendingSlot : null"
                            :aria-label="isToday ? item.label + ' check-in' : null"
                            :aria-pressed="isToday ? item.done : null"
                            :title="isToday && item.done ? 'Undo ' + item.label + ' check-in' : null"
                            v-on="isToday ? { click: () => toggle(item) } : {}">
                            <span>
                                <span class="daily-essentials__label"><i class="ph-light" :class="item.icon" aria-hidden="true"></i>{{ item.label }}</span>
                                <span class="daily-essentials__state">{{ pendingSlot === item.slot ? 'Saving…' : item.display }}</span>
                            </span>
                            <span v-if="isToday || item.done" class="daily-essentials__tick" aria-hidden="true"><i v-if="item.done" class="ph-light ph-check"></i></span>
                        </component>
                        <p v-if="item.slot === 'morning-water'" class="daily-essentials__note">{{ isToday ? 'Log its volume under Water.' : 'Volume is recorded under Water.' }}</p>
                        <p v-else-if="item.note" class="daily-essentials__note">{{ item.note }}</p>
                        </template>
                    </div>
                </div>
                <p v-if="error" class="daily-essentials__error" role="alert">{{ error }}</p>
            </section>`,
    };
})();
