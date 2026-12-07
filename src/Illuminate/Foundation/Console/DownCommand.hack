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
                ->service<MaintenanceModeEvents>()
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
        $retry = self::getRetryTime($input->option('retry'));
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
            'except' => $this->app->maintenanceExcludedPaths(),
            'redirect' => $redirect,
            'retry' => $retry,
            'refresh' => $refresh,
            'secret' => $secret,
            'status' => $status,
            'template' => $template,
        );
    }

    private static function redirectPath(?string $path): ?string {
        if ($path is null || $path === '') return null;
        if (
            Regex\matches($path, re'/[\x00-\x20\x5c\x7f]/') ||
            Str\contains($path, '://')
        ) throw new CommandUsageError('Expected a local path for --redirect');
        return '/'.Str\trim($path, '/');
    }

    private static function getRetryTime(?string $retry): ?arraykey {
        if ($retry is null || $retry === '') return null;
        if (\is_numeric($retry)) {
            $seconds = (int)$retry;
            return $seconds > 0 ? $seconds : null;
        }
        try {
            $utc = new \DateTimeZone('UTC');
            $date = new \DateTimeImmutable($retry, $utc);
            return $date->setTimezone($utc)->format('D, d M Y H:i:s \\G\\M\\T')
                as string;
        } catch (\Exception $_) {
            return null;
        }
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
