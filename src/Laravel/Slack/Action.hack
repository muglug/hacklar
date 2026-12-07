namespace Laravel\Slack;

use namespace HH\Lib\{C, Dict};
use namespace Laravel\Slack\_Private;
type EncodedAction =
    shape('name' => string, 'json' => string, 'error' => ?string);

// Code a button or menu runs when someone uses it. The action's fields travel
// inside the message as JSON, so keep them to IDs. Register each action class
// with the Bot. Its name defaults to the class name: override actionName() to
// keep old messages working after a rename.
abstract class Action {
    public static function actionName(): string {
        return nameof static;
    }

    abstract public static function fromFields(
        dict<string, mixed> $fields,
    ): this;

    abstract public function fields(): dict<string, mixed>;

    abstract public function handle(
        \Laravel\Slack\Interaction $interaction,
    ): Awaitable<void>;

    // Options for the queued job that runs the action.
    public function jobOptions(): \Hacklar\JobOptions {
        return shape();
    }

    final public static function encode(
        \Laravel\Slack\Action $action,
    ): \Laravel\Slack\EncodedAction {
        $name = $action::actionName();
        $fields = $action->fields();
        if (C\is_empty($fields))
            return shape('name' => $name, 'json' => '{}', 'error' => null);
        $error = null;
        $json = \json_encode_with_error(
            $fields,
            inout $error,
            \JSON_UNESCAPED_SLASHES | \JSON_UNESCAPED_UNICODE,
        );
        if ($error is nonnull || !($json is string))
            return shape(
                'name' => $name,
                'json' => '',
                'error' => $error is nonnull ? $error[1] : 'invalid JSON',
            );
        return shape('name' => $name, 'json' => $json, 'error' => null);
    }

    final public static function id(
        string $name,
        string $kind,
        string $carried,
    ): string {
        return $name.'#'.(\hash('fnv1a32', $kind."\0".$carried) as string);
    }

    final public static function pickerID(
        \Laravel\Slack\Action $action,
    ): string {
        $encoded = self::encode($action);
        return $encoded['name'].'#'.$encoded['json'];
    }

    final public static function decodeFields(
        string $json,
    ): ?dict<string, mixed> {
        $data = _Private\decode($json);
        if ($data is vec<_> && C\is_empty($data)) return dict[];
        if (!($data is dict<_, _>)) return null;
        return Dict\map_keys($data, $key ==> (string)$key);
    }
}
