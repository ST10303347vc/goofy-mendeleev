(() => {
    const goals = [
        { key: 'alcohol', label: 'Alcohol-free', icon: 'ph-wine' },
        { key: 'cannabis', label: 'Cannabis-free', icon: 'ph-plant' },
    ];

    window.HealthQuit = {
        name: 'HealthQuit',
        props: {
            habits: { type: Array, default: () => [] },
            addGoal: { type: Function, required: true },
            logLapse: { type: Function, required: true },
            isToday: Boolean,
        },
        data() { return { pending: null, error: '' }; },
        computed: {
            goals() {
                return goals.map(goal => ({
                    ...goal,
                    habit: this.habits.find(habit => habit.kind === 'quit' && habit.health_goal === goal.key),
                }));
            },
        },
        watch: { isToday() { this.error = ''; } },
        methods: {
            async record(goal) {
                if (!this.isToday || this.pending || goal.habit?.lapsed_today) return;
                this.pending = goal.key;
                this.error = '';
                try {
                    if (goal.habit) await this.logLapse(goal.habit);
                    else await this.addGoal(goal.key);
                } catch (error) {
                    this.error = error?.message || 'Could not save this goal. Try again.';
                } finally {
                    this.pending = null;
                }
            },
        },
        template: `
            <section v-if="isToday" class="health-quit" aria-label="Quit goals">
                <header class="health-quit__heading"><h2>Quit goals</h2><span>Today</span></header>
                <div class="health-quit__goals">
                    <div v-for="goal in goals" :key="goal.key" class="health-quit__goal">
                        <div>
                            <h3><i class="ph-light" :class="goal.icon" aria-hidden="true"></i>{{ goal.label }}</h3>
                            <p class="health-quit__count" aria-live="polite">
                                <template v-if="goal.habit">
                                    <strong>{{ goal.habit.streak }}</strong>
                                    {{ goal.habit.streak === 1 ? 'completed clean day' : 'completed clean days' }}
                                </template>
                                <template v-else>Tracking off</template>
                            </p>
                        </div>
                        <span v-if="goal.habit?.lapsed_today" class="health-quit__lapse" role="status">Lapse logged today</span>
                        <button v-else type="button" class="health-quit__action" :class="{ 'health-quit__start': !goal.habit }"
                                :aria-label="goal.habit ? 'Log lapse for ' + goal.label : 'Start tracking ' + goal.label"
                                :disabled="!!pending" @click="record(goal)">
                            {{ pending === goal.key ? 'Saving…' : goal.habit ? 'Log lapse' : 'Start tracking' }}
                        </button>
                    </div>
                </div>
                <p v-if="goals.some(goal => goal.habit)" class="health-quit__note">Clean days count at the end of each day. Logging a lapse starts a new streak tomorrow.</p>
                <p v-if="error" class="health-quit__error" role="alert">{{ error }}</p>
            </section>`,
    };
})();
