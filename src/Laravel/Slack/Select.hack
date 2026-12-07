namespace Laravel\Slack;

use namespace HH\Lib\Str;
use namespace Laravel\Slack\_Private;
// A static menu of up to 100 options, all running one type of action.
final class Select implements \Laravel\Slack\Element {
    public function __construct(
        public vec<\Laravel\Slack\Option> $options,
        public string $placeholder = '',
    ) {}
    public function element(): dict<string, mixed> {
        return
            self::choices('static_select', $this->placeholder, $this->options);
    }

    public static function choices(
        string $kind,
        string $placeholder,
        vec<\Laravel\Slack\Option> $options,
    ): dict<string, mixed> {
        $name = '';
        $values = vec[];
        $wired = vec[];
        foreach ($options as $option) {
            $encoded = \Laravel\Slack\Action::encode($option->action);
            if ($name === '') $name = $encoded['name'];
            $values[] = $encoded['json'];
            $wired[] = dict[
                'text' => _Private\plain($option->label),
                'value' => $encoded['json'],
            ];
        }
        $menu = dict[
            'type' => $kind,
            'action_id' => \Laravel\Slack\Action::id(
                $name,
                $kind,
                Str\join($values, "\n"),
            ),
            'options' => $wired,
        ];
        if ($placeholder !== '')
            $menu['placeholder'] = _Private\plain($placeholder);
        return $menu;
    }
}
