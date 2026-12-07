namespace Laravel\Slack\_Private;

use namespace HH\Lib\{C, Str};
use type Laravel\Slack\{
    Actions,
    Block,
    Button,
    Confirm,
    Context,
    ConversationsSelect,
    Element,
    Header,
    Image,
    Markdown,
    Message,
    Option,
    Overflow,
    Section,
    Select,
    UsersSelect,
};

// Slack's documented Block Kit limits, checked before a message is sent.
final class MessageCheck {
    private string $place = 'the message';
    private vec<string> $problems = vec[];

    public function message(Message $message): vec<string> {
        if ($message->text->isEmpty()) $this->fail('has no text');
        $count = C\count($message->blocks);
        if ($count > 50)
            $this->fail(Str\format('has %d blocks; Slack allows 50', $count));
        foreach ($message->blocks as $i => $block)
            $this->block($i + 1, $block);
        return $this->problems;
    }

    private function block(int $number, Block $block): void {
        $this->place = Str\format('block %d (%s)', $number, $block->kind());
        if ($block is Header) {
            $this->length('text', $block->text, 150);
        } else if ($block is Section) {
            $this->section($block);
        } else if ($block is Image) {
            $this->image($block);
        } else if ($block is Context) {
            $this->count('elements', C\count($block->elements), 1, 10);
            foreach ($block->elements as $element) {
                if ($element is Markdown) {
                    $this->length('text', $element->text, 3000);
                } else if ($element is Image) {
                    $this->elementImage($element);
                }
            }
        } else if ($block is Actions) {
            $this->count('elements', C\count($block->elements), 1, 25);
            foreach ($block->elements as $element) {
                if ($element is Image) {
                    $this->fail(
                        'has an image; images go in sections and context blocks',
                    );
                    continue;
                }
                $this->element($element);
            }
        }
    }

    private function section(Section $section): void {
        $text = $section->text?->text ?? '';
        if ($text === '' && C\is_empty($section->fields))
            $this->fail('needs text or fields');
        $this->length('text', $text, 3000);
        $fields = C\count($section->fields);
        if ($fields > 10)
            $this->fail(Str\format('has %d fields; Slack allows 10', $fields));
        foreach ($section->fields as $field)
            $this->length('a field', $field->markdown()->text, 2000);
        $accessory = $section->accessory;
        if ($accessory is nonnull) $this->element($accessory);
    }

    private function element(Element $element): void {
        if ($element is Button) {
            $this->button($element);
        } else if ($element is Image) {
            $this->elementImage($element);
        } else if ($element is Select) {
            $this->choices(
                'a menu',
                $element->placeholder,
                $element->options,
                100,
            );
        } else if ($element is Overflow) {
            $this->choices('an overflow menu', '', $element->options, 5);
        } else if ($element is UsersSelect) {
            $this->picker($element->placeholder, $element->action);
        } else if ($element is ConversationsSelect) {
            $this->picker($element->placeholder, $element->action);
        }
    }

    private function choices(
        string $what,
        string $placeholder,
        vec<Option> $options,
        int $most,
    ): void {
        $this->length("a menu's placeholder", $placeholder, 150);
        $this->count($what."'s options", C\count($options), 1, $most);
        $name = '';
        foreach ($options as $option) {
            $this->length("an option's label", $option->label, 75);
            $action = \Laravel\Slack\Action::encode($option->action);
            $this->action("an option's action", $action, $action['json'], 150);
            if ($name !== '' && $action['name'] !== $name)
                $this->fail(Str\format(
                    "has options with the actions %s and %s; a menu's options run one type of action",
                    $name,
                    $action['name'],
                ));
            if ($name === '') $name = $action['name'];
        }
    }

    private function picker(
        string $placeholder,
        \Laravel\Slack\Action $action,
    ): void {
        $this->length("a menu's placeholder", $placeholder, 150);
        $encoded = \Laravel\Slack\Action::encode($action);
        $this->action(
            "a menu's action",
            $encoded,
            $encoded['name'].'#'.$encoded['json'],
            255,
        );
    }

    private function action(
        string $what,
        \Laravel\Slack\EncodedAction $action,
        string $carried,
        int $most,
    ): void {
        $error = $action['error'];
        if ($error is nonnull) {
            $this->fail(Str\format(
                "has an action %s that couldn't be encoded: %s",
                $action['name'],
                $error,
            ));
            return;
        }
        $this->limit(
            $what,
            $carried,
            $most,
            ", so keep an action's fields to IDs",
        );
    }

    private function button(Button $button): void {
        $this->length("a button's label", $button->label, 75);
        $this->length("a button's URL", $button->url, 3000);
        $action = $button->action;
        if ($button->url !== '' && $action is nonnull) {
            $this->fail('has a button with a URL and an action; give it one');
        } else if ($action is nonnull) {
            $encoded = \Laravel\Slack\Action::encode($action);
            $this->action(
                "a button's action",
                $encoded,
                $encoded['json'],
                2000,
            );
        }
        $confirm = $button->confirm;
        if ($confirm is nonnull) $this->confirm($confirm);
    }

    private function confirm(Confirm $confirm): void {
        list($title, $yes, $no) = $confirm->labels();
        $this->length("a confirmation's title", $title, 100);
        $this->length("a confirmation's text", $confirm->text, 300);
        $this->length("a confirmation's button", $yes, 30);
        $this->length("a confirmation's button", $no, 30);
    }

    private function image(Image $image): void {
        $this->length('the image URL', $image->url, 3000);
        $this->length('the alternative text', $image->altText, 2000);
        $this->length('the title', $image->title, 2000);
    }

    private function elementImage(Image $image): void {
        $this->image($image);
        if ($image->title !== '')
            $this->fail(
                'has an image with a title; only image blocks have titles',
            );
    }

    private function length(string $what, string $text, int $most): void {
        $this->limit($what, $text, $most, '');
    }

    private function limit(
        string $what,
        string $text,
        int $most,
        string $advice,
    ): void {
        $length = characters($text);
        if ($length > $most)
            $this->fail(Str\format(
                '%s has %s characters; Slack allows %s%s',
                $what,
                thousands($length),
                thousands($most),
                $advice,
            ));
    }

    private function count(
        string $what,
        int $count,
        int $least,
        int $most,
    ): void {
        if ($count < $least || $count > $most)
            $this->fail(Str\format(
                'has %d %s; Slack allows %d to %d',
                $count,
                $what,
                $least,
                $most,
            ));
    }

    private function fail(string $problem): void {
        $this->problems[] = $this->place.': '.$problem;
    }
}
