(() => {
    window.CloudAuthGate = {
        emits: ['authenticated'],
        data() {
            return {
                tab: 'login',
                email: '',
                password: '',
                displayName: '',
                busy: false,
                error: '',
            };
        },
        computed: {
            detectedTimezone() {
                try {
                    return Intl.DateTimeFormat().resolvedOptions().timeZone || 'UTC';
                } catch {
                    return 'UTC';
                }
            },
        },
        methods: {
            switchTab(next) {
                if (this.busy) return;
                this.tab = next;
                this.error = '';
            },
            async submit() {
                if (this.busy) return;
                this.busy = true;
                this.error = '';
                const url = this.tab === 'register' ? '/api/auth/register' : '/api/auth/login';
                const payload =
                    this.tab === 'register'
                        ? {
                              email: this.email.trim(),
                              password: this.password,
                              display_name: this.displayName.trim() || undefined,
                              timezone: this.detectedTimezone,
                          }
                        : {
                              email: this.email.trim(),
                              password: this.password,
                          };
                try {
                    const response = await fetch(url, {
                        method: 'POST',
                        headers: { 'Content-Type': 'application/json' },
                        body: JSON.stringify(payload),
                        cache: 'no-store',
                    });
                    const data = await response.json().catch(() => ({}));
                    if (!response.ok) {
                        throw new Error(data.error || 'Could not sign in. Check your details and try again.');
                    }
                    this.password = '';
                    this.$emit('authenticated', data.user || null);
                } catch (err) {
                    this.error = err.message;
                } finally {
                    this.busy = false;
                }
            },
        },
        template: `
          <div class="auth-gate-overlay" role="dialog" aria-modal="true" aria-labelledby="auth-gate-title">
            <section class="auth-gate-panel">
              <header class="auth-gate-header">
                <h2 id="auth-gate-title">Goofy Mendeleev</h2>
                <p>Personal tracker &amp; performance workspace</p>
              </header>
              <div class="auth-gate-tabs" role="tablist">
                <button type="button" role="tab" :aria-selected="tab === 'login'" :class="{ active: tab === 'login' }" @click="switchTab('login')" :disabled="busy">Sign in</button>
                <button type="button" role="tab" :aria-selected="tab === 'register'" :class="{ active: tab === 'register' }" @click="switchTab('register')" :disabled="busy">Create account</button>
              </div>
              <form class="auth-gate-form" @submit.prevent="submit">
                <label>Email
                  <input type="email" v-model="email" required autocomplete="email" placeholder="you@example.com" :disabled="busy">
                </label>
                <label v-if="tab === 'register'">Display name
                  <input type="text" v-model="displayName" maxlength="80" autocomplete="name" placeholder="Optional" :disabled="busy">
                </label>
                <label>Password
                  <input type="password" v-model="password" required minlength="8" :autocomplete="tab === 'register' ? 'new-password' : 'current-password'" placeholder="At least 8 characters" :disabled="busy">
                </label>
                <p v-if="tab === 'register'" class="auth-gate-tz">Timezone: {{ detectedTimezone }}</p>
                <p v-if="error" class="auth-gate-error" role="alert">{{ error }}</p>
                <button type="submit" class="auth-gate-primary" :disabled="busy || !email.trim() || password.length < 8">
                  {{ busy ? 'Working…' : tab === 'register' ? 'Create account' : 'Sign in' }}
                </button>
              </form>
            </section>
          </div>
        `,
    };
})();
