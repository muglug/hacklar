namespace Illuminate\Foundation\Console;

use type HackCompat\Console\InputOption;
use namespace HH\Lib\{C, Str};

/**
 * Laravel's make:channel. Class-based channels are not registered by
 * class name here (see Broadcasting\Broadcasters\Broadcaster), so the
 * generated class's async join() takes the user and the channel name's
 * parameters, as a channel callback does, and is registered through a
 * closure.
 */
final class ChannelMakeCommand extends \Illuminate\Console\GeneratorCommand {
    protected string $type = 'Channel';

    protected string $description = 'Create a new channel class';

    public function getName(): string {
        return 'make:channel';
    }

    <<__Override>>
    protected function getOptions(): vec<InputOption> {
        return vec[
            new InputOption(
                'force',
                'f',
                InputOption::VALUE_NONE,
                'Create the class even if the channel already exists',
            ),
        ];
    }

    // Build the class with the given name.
    <<__Override>>
    protected function buildClass(string $name): string {
        $model = Str\split($this->userProviderModel() ?? '', '\\');
        $userModel = C\lastx($model);
        return Str\replace(
            Str\replace(parent::buildClass($name), 'DummyUser', $userModel),
            '{{ userModel }}',
            $userModel,
        );
    }

    // Get the stub file for the generator.
    protected function getStub(): string {
        return $this->resolveStubPath('/stubs/channel.stub');
    }

    // Get the default namespace for the class.
    <<__Override>>
    protected function getDefaultNamespace(string $rootNamespace): string {
        return $rootNamespace.'\\Broadcasting';
    }
}
