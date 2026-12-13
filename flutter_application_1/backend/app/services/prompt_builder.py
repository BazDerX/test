STYLES = {'scandinavian': 'Scandinavian, pale wood, airy functional design', 'warm_minimal': 'warm minimalism, natural tactile materials, uncluttered', 'modern': 'contemporary modern, clean lines', 'classic': 'classic elegant interior, balanced proportions'}
PALETTES = {'beige': 'sand beige and cream', 'sage': 'sage green and neutral linen', 'brown': 'warm brown and natural oak', 'gray': 'light gray and soft white', 'forest': 'forest green with warm neutral accents'}
NEGATIVE = 'floating furniture, distorted architecture, blocked windows, warped doors, unrealistic perspective, text, watermark, clutter'


def build_prompt(request, tokenizer):
    room = 'living room' if request.room_type == 'living' else 'bedroom'
    prefix = (f'Photorealistic {room}, {STYLES[request.style]}, '
              f'{PALETTES[request.palette]}.')
    description = request.prompt.strip()
    prompt = f'{prefix} {description}'
    if len(tokenizer(prompt, verbose=False).input_ids) <= tokenizer.model_max_length:
        return prompt
    # Keep the user's original text and count CLIP's special tokens as well.
    low, high = 0, len(description)
    while high - low > 1:
        midpoint = (low + high) // 2
        candidate = f'{prefix} {description[:midpoint]}'
        if len(tokenizer(candidate, verbose=False).input_ids) <= tokenizer.model_max_length:
            low = midpoint
        else:
            high = midpoint
    return f'{prefix} {description[:low]}'.rstrip()
