namespace Illuminate\Console;

/**
 * Laravel's confirmation before a command runs in production. The using
 * command supplies the application through getLaravel(), and the
 * callback returns whether to ask.
 */
trait ConfirmableTrait {
    require extends Command;

    abstract public function getLaravel(
    ): \HackCompat\Foundation\ApplicationEnvironment;

    // Confirm before proceeding with the action. --force skips the
    // question.
    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    public async function confirmToProceed(
        string $warning = 'Application In Production',
        ?(function(): bool) $callback = null,
    ): Awaitable<bool> {
        $callback ??= $this->getDefaultConfirmCallback();

        $shouldConfirm = $callback();

        if ($shouldConfirm) {
            if ($this->option('force') is nonnull) {
                return true;
            }

            await $this->components->alert($warning);

            $confirmed = await $this->components
                ->confirm('Are you sure you want to run this command?', false);

            if (!$confirmed) {
                await $this->components->warn('Command cancelled.');

                return false;
            }
        }

        return true;
    }

    // Get the default confirmation callback.
    protected function getDefaultConfirmCallback(): (function(): bool) {
        return () ==> $this->getLaravel()->environment() === 'production';
    }
}
