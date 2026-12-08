namespace Illuminate\Console\Scheduling;

use type Illuminate\Console\Application;
use type Illuminate\Support\ProcessUtils;

/**
 * Laravel's shell command line for an event: output redirection, the
 * background wrapper that reports to schedule:finish, and sudo for a
 * configured user. HHVM runs on Unix only, so the Windows forms and the
 * Laravel Cloud tee are not ported.
 */
final class CommandBuilder {
    public function buildCommand(Event $event): string {
        if ($event->runInBackground)
            return $this->buildBackgroundCommand($event);
        return $this->buildForegroundCommand($event);
    }

    protected function buildForegroundCommand(Event $event): string {
        $output = ProcessUtils::escapeArgument($event->output);
        return $this->ensureCorrectUser(
            $event,
            ($event->command ?? '').
            ($event->shouldAppendOutput ? ' >> ' : ' > ').
            $output.
            ' 2>&1',
        );
    }

    protected function buildBackgroundCommand(Event $event): string {
        $output = ProcessUtils::escapeArgument($event->output);
        $redirect = $event->shouldAppendOutput ? ' >> ' : ' > ';
        $finished = Application::formatCommandString('schedule:finish').
            ' "'.
            $event->mutexName().
            '"';
        return $this->ensureCorrectUser(
            $event,
            '('.
            ($event->command ?? '').
            $redirect.
            $output.
            ' 2>&1 ; '.
            $finished.
            ' "$?") > '.
            ProcessUtils::escapeArgument($event->getDefaultOutput()).
            ' 2>&1 &',
        );
    }

    protected function ensureCorrectUser(
        Event $event,
        string $command,
    ): string {
        $user = $event->user;
        return $user is nonnull && $user !== ''
            ? 'sudo -u '.
            $user.
            ' -- sh -c '.
            ProcessUtils::escapeArgument($command)
            : $command;
    }
}
