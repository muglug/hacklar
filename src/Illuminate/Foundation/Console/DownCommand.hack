namespace Illuminate\Foundation\Console;

use namespace HH\Lib\{Regex, SecureRandom, Str, Vec};
use type Illuminate\Console\Application as Artisan;
use type Illuminate\Console\CommandInput;
use type Illuminate\Contracts\Foundation\MaintenanceModePayload;
use type Illuminate\Foundation\Application;
use type Illuminate\Foundation\Events\MaintenanceModeEnabled;
use type Hacklar\{
    CommandFailed,
    CommandUsageError,
    MaintenanceModeEvents,
    MaintenanceModeView,
    OptionType,
};

final class DownCommand extends \Illuminate\Console\Command {
    public function __construct(
        private Application $app,
        private ?MaintenanceModeView $view = null,
    ) {}

    public function register(Artisan $artisan): void {
        $artisan->options(
            'down [--redirect=PATH] [--render=VIEW] [--retry=SECONDS_OR_DATE] [--refresh=SECONDS] [--secret=PHRASE] [--with-secret] [--status=CODE]',
            0,
            0,
            dict[
                'redirect' => OptionType::VALUE,
                'render' => OptionType::VALUE,
                'retry' => OptionType::VALUE,
                'refresh' => OptionType::VALUE,
                'secret' => OptionType::VALUE,
                'with-secret' => OptionType::FLAG,
                'status' => OptionType::VALUE,
            ],
            $input ==> $this->handle($input),
        );
    }

    public async function handle(CommandInput $input): Awaitable<void> {
        $this->setInput($input);
        try {
            $mode = $this->app->maintenanceMode();
            $wasAlreadyDown = await $mode->active();
            $payload = await $this->getDownFilePayload($input);
            await $mode->activate($payload);
            await $this->app
                ->get<MaintenanceModeEvents>()
                ->dispatcher
                ->dispatch(new MaintenanceModeEnabled());
        } catch (CommandUsageError $error) {
            throw $error;
        } catch (\Exception $error) {
            throw new CommandFailed(
                'Failed to enter maintenance mode: '.$error->getMessage().'.',
                1,
                $error,
            );
        }

        await $input->io->line(
            $wasAlreadyDown
                ? 'Maintenance mode options updated.'
                : 'Application is now in maintenance mode.',
        );
        $secret = $payload['secret'] ?? null;
        if ($secret is nonnull) {
            $path = '/'.
                Str\join(
                    Vec\map(
                        Str\split($secret, '/'),
                        $part ==> \rawurlencode($part),
                    ),
                    '/',
                );
            await $input->io
                ->line('You may bypass maintenance mode via ['.$path.'].');
        }
    }

    private async function getDownFilePayload(
        CommandInput $input,
    ): Awaitable<MaintenanceModePayload> {
        $redirect = self::redirectPath($input->option('redirect'));
        $retry = $this->getRetryTime($input->option('retry'));
        $refresh = $input->option('refresh') is null
            ? null
            : (string)$input->integerBetween('refresh', 0, 0, \PHP_INT_MAX);
        $status = $input->integerBetween('status', 503, 100, 599);
        $secret = self::getSecret($input);
        $view = $input->option('render');
        $template = null;
        if ($view is nonnull)
            $template =
                await $this->prerenderView($view, $input->option('retry'));
        return shape(
            'except' => $this->excludedPaths(),
            'redirect' => $redirect,
            'retry' => $retry,
            'refresh' => $refresh,
            'secret' => $secret,
            'status' => $status,
            'template' => $template,
        );
    }

    // The paths the maintenance middleware lets through: the application's
    // and those set with PreventRequestsDuringMaintenance::except().
    private function excludedPaths(): vec<string> {
        return (
            new \Illuminate\Foundation\Http\Middleware\PreventRequestsDuringMaintenance(
                $this->app,
                $this->app->maintenanceExcludedPaths(),
            )
        )->getExcludedPaths();
    }

    private static function redirectPath(?string $path): ?string {
        if ($path is null || $path === '') return null;
        if (
            Regex\matches($path, re'/[\x00-\x20\x5c\x7f]/') ||
            Str\contains($path, '://')
        ) throw new CommandUsageError('Expected a local path for --redirect');
        return '/'.Str\trim($path, '/');
    }

    // Seconds, or a date Laravel's Carbon::parse() reads (absolute, relative
    // to the application's clock, or @timestamp) as an HTTP date in GMT.
    // Dates without a zone are read in the default timezone.
    private function getRetryTime(?string $retry): ?arraykey {
        if ($retry is null || $retry === '') return null;
        if (\is_numeric($retry)) {
            $seconds = (int)$retry;
            return $seconds > 0 ? $seconds : null;
        }
        $now = $this->app->bound<\Hacklar\Clock>()
            ? $this->app->get<\Hacklar\Clock>()->timestamp()
            : \time();
        $timestamp = \strtotime($retry, $now);
        if (!($timestamp is int)) return null;
        return \gmdate('D, d M Y H:i:s \\G\\M\\T', $timestamp) as string;
    }

    private static function getSecret(CommandInput $input): ?string {
        $option = $input->option('secret');
        if ($option is null)
            return $input->flag('with-secret')
                ? SecureRandom\string(
                    32,
                    'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789',
                )
                : null;
        $secret = Str\trim($option, '/');
        if ($secret === '' || Regex\matches($secret, re'/[\x00-\x1f\x7f]/'))
            throw new CommandUsageError('Expected a path phrase for --secret');
        return $secret;
    }

    private function prerenderView(
        string $view,
        ?string $retryAfter,
    ): Awaitable<string> {
        $renderer = $this->view;
        if ($renderer is null)
            throw new CommandUsageError(
                'Configure a maintenance view renderer to use --render',
            );
        return $renderer->render($view, $retryAfter);
    }
}
