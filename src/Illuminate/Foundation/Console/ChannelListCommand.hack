namespace Illuminate\Foundation\Console;

use namespace HH\Lib\{C, Math, Str, Vec};
use type Illuminate\Broadcasting\Broadcasters\{Broadcaster, ChannelAuthorizer};
use type Illuminate\Broadcasting\BroadcastManager;
use type Illuminate\Console\{Application as Artisan, CommandInput};
use type Illuminate\Console\View\Components\Component;
use type Illuminate\Contracts\Broadcasting\Broadcaster as BroadcasterContract;
use type Illuminate\Foundation\Application;

/**
 * Laravel's channel:list. Hack differences:
 * - The broadcaster is the container's Broadcaster contract binding, else
 *   the BroadcastManager's default connection, where Laravel injects the
 *   contract into handle(). Only broadcasters extending the base
 *   Broadcaster list channels; another has none.
 * - Channel authorizers are closures, so every resolver shows as Closure
 *   (class-based channels are not ported).
 * - The App\Providers\BroadcastServiceProvider warning looks for its
 *   .hack file.
 * - The terminal width comes from resolveTerminalWidthUsing(), then
 *   COLUMNS, then 80.
 */
final class ChannelListCommand extends \Illuminate\Console\Command {
    protected string $description =
        'List all registered private broadcast channels';

    // The terminal width resolver callback.
    private static ?(function(): int) $terminalWidthResolver = null;

    public function __construct(private Application $laravel) {}

    public function register(Artisan $artisan): void {
        $this->setApplication($artisan);
        $artisan->options(
            'channel:list',
            0,
            0,
            dict[],
            $input ==> $this->handle($input),
        );
        $artisan->describe('channel:list', $this->description);
    }

    // Execute the console command.
    public async function handle(CommandInput $input): Awaitable<void> {
        $this->setInput($input);
        $channels = $this->channels();

        if (
            !$this->laravel
                ->providerIsLoaded(
                    'App\\Providers\\BroadcastServiceProvider',
                ) &&
            \file_exists(
                $this->laravel->path('Providers/BroadcastServiceProvider.hack'),
            )
        ) {
            await $this->components->warn(
                'The [App\\Providers\\BroadcastServiceProvider] has not been loaded. Your private channels may not be loaded.',
            );
        }

        if (C\is_empty($channels)) {
            await $this->components->error(
                "Your application doesn't have any private broadcasting channels.",
            );
        } else {
            await $this->displayChannels($channels);
        }
    }

    // Hack-only: the broadcaster's channels.
    private function channels(): dict<string, ChannelAuthorizer> {
        $container = $this->laravel->container();
        $broadcaster = null;
        if ($container->bound<BroadcasterContract>()) {
            $broadcaster = $container->get<BroadcasterContract>();
        } else if ($container->bound<BroadcastManager>()) {
            $broadcaster = $container->get<BroadcastManager>()->connection();
        }
        return $broadcaster is Broadcaster
            ? dict($broadcaster->getChannels()->all())
            : dict[];
    }

    // Display the channel information on the console.
    protected async function displayChannels(
        dict<string, ChannelAuthorizer> $channels,
    ): Awaitable<void> {
        $output = $this->getOutput();
        foreach ($this->forCli($channels) as $line) {
            await $output->line(Component::formatFor($output, $line));
        }
    }

    // Convert the given channels to regular CLI output.
    protected function forCli(
        dict<string, ChannelAuthorizer> $channels,
    ): vec<string> {
        $maxChannelName = Math\max(Vec\map(
            Vec\keys($channels),
            $channelName ==> Str\length($channelName),
        )) ??
            0;

        $terminalWidth = self::getTerminalWidth();

        $channelCount =
            $this->determineChannelCountOutput($channels, $terminalWidth);

        $lines = Vec\sort(Vec\map_with_key(
            $channels,
            ($channelName, $_channel) ==> {
                $resolver = 'Closure';

                $spaces = Str\repeat(
                    ' ',
                    Math\maxva(
                        $maxChannelName + 6 - Str\length($channelName),
                        0,
                    ),
                );

                $dots = Str\repeat('.', Math\maxva(
                    $terminalWidth -
                        Str\length($channelName.$spaces.$resolver) -
                        6,
                    0,
                ));

                $dots = $dots === '' ? $dots : ' '.$dots;

                return Str\format(
                    '  <fg=blue;options=bold>%s</> %s<fg=white>%s</><fg=#6C7280>%s</>',
                    $channelName,
                    $spaces,
                    $resolver,
                    $dots,
                );
            },
        ));

        return Vec\concat(vec[''], $lines, vec['', $channelCount, '']);
    }

    // Determine and return the output for displaying the number of
    // registered channels in the CLI output.
    protected function determineChannelCountOutput(
        dict<string, ChannelAuthorizer> $channels,
        int $terminalWidth,
    ): string {
        $channelCountText = 'Showing ['.C\count($channels).'] private channels';

        $offset =
            Math\maxva($terminalWidth - Str\length($channelCountText) - 2, 0);

        $spaces = Str\repeat(' ', $offset);

        return $spaces.
            '<fg=blue;options=bold>Showing ['.
            C\count($channels).
            '] private channels</>';
    }

    // Get the terminal width.
    public static function getTerminalWidth(): int {
        $resolver = self::$terminalWidthResolver;
        if ($resolver is nonnull) return $resolver();
        $columns = \getenv('COLUMNS');
        return $columns is string && (int)$columns > 0 ? (int)$columns : 80;
    }

    // Set a callback that should be used when resolving the terminal width.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function resolveTerminalWidthUsing(
        ?(function(): int) $resolver,
    ): void {
        self::$terminalWidthResolver = $resolver;
    }
}
