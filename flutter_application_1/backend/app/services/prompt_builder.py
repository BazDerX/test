"""SD 1.5 prompt preparation. Never silently truncate or guess unknown Mongolian."""
import re

from ..core.errors import ServiceError

STYLES = {'scandinavian': 'Scandinavian', 'warm_minimal': 'warm minimalism',
          'modern': 'contemporary modern', 'classic': 'classic elegant'}
PALETTES = {'beige': 'sand beige and cream', 'sage': 'sage green and neutral linen',
            'brown': 'warm brown and natural oak', 'gray': 'light gray and soft white',
            'forest': 'forest green with warm neutral accents'}
NEGATIVE = ('blurry, low resolution, illustration, cartoon, distorted furniture, warped walls, '
            'floating objects, duplicate objects, text, watermark')
PHOTO = 'Interior photograph, realistic materials, natural daylight, sharp focus, detailed textures, architectural photography'

# Longest phrase wins. Preserve English names, punctuation, quantities and ordering.
TERMS = {
    'зочны өрөө': 'living room', 'гал тогоо': 'kitchen', 'ажлын өрөө': 'office', 'унтлагын өрөө': 'bedroom',
    'орчин үеийн': 'modern', 'скандинав': 'Scandinavian', 'скандинавын': 'Scandinavian',
    'минималист': 'minimalist', 'минимал': 'minimalist', 'сонгодог': 'classic',
    'хар ногоон': 'dark green', 'гүн ногоон': 'dark green', 'бараан ногоон': 'dark green',
    'хар хөх': 'navy blue', 'цайвар шаргал': 'light beige', 'шаргал': 'beige', 'шаргал өнгөтэй': 'beige', 'шаргалдуу': 'beige',
    'беж': 'beige', 'беж өнгийн': 'beige', 'бор': 'brown', 'саарал': 'gray',
    'хар': 'black', 'цагаан': 'white', 'ногоон': 'green', 'хөх': 'blue', 'цэнхэр': 'blue',
    'улаан': 'red', 'шар': 'yellow', 'ягаан': 'pink', 'улбар шар': 'orange',
    'цайвар': 'light', 'бараан': 'dark', 'дулаан': 'warm', 'зөөлөн': 'soft',
    'хилэн': 'velvet', 'хилэн бүрээстэй': 'velvet', 'царс модоор': 'oak', 'царс модны': 'oak', 'царс': 'oak', 'царсан': 'oak', 'царс модон': 'oak',
    'царс модоор хийсэн': 'oak', 'модон': 'wooden', 'мод': 'wood',
    'гантиг': 'marble', 'гантиган': 'marble', 'гантиг чулуун': 'marble',
    'арьсан': 'leather', 'даавуун': 'fabric', 'шилэн': 'glass', 'төмөр': 'metal',
    'буйдан': 'sofa', 'диван': 'sofa', 'булангийн буйдан': 'sectional sofa',
    'кофены ширээ': 'coffee table', 'жижиг ширээ': 'coffee table', 'ширээ': 'table',
    'хоолны ширээ': 'dining table', 'ажлын ширээ': 'desk', 'сандал': 'chair',
    'ор': 'bed', 'давхар ор': 'bunk bed', 'дэр': 'pillows', 'хөнжил': 'duvet',
    'тавилга': 'furniture', 'номын тавиур': 'bookshelf', 'тавиур': 'shelf',
    'шүүгээ': 'wardrobe', 'хивс': 'rug', 'хөшиг': 'curtains', 'толь': 'mirror',
    'тасалгааны ургамал': 'indoor plants', 'тасалгааны цэцэг': 'indoor plants',
    'ургамал': 'plants', 'тасалгааны ногоон ургамал': 'green indoor plants', 'цэцэг': 'flowers', 'зураг': 'picture', 'зурагт': 'TV',
    'гэрэл': 'lighting', 'гэрэлтүүлэг': 'lighting', 'чийдэн': 'lamp',
    'байгалийн гэрэл': 'natural light', 'нарны гэрэл': 'sunlight',
    'цонх': 'window', 'шал': 'floor', 'хана': 'wall', 'хаалга': 'door', 'тааз': 'ceiling',
    'дугуй': 'round', 'бөөрөнхий': 'round', 'дөрвөн': 'four', 'дөрвөлжин': 'square', 'том': 'large', 'жижиг': 'small',
    'цэлгэр': 'spacious', 'энгийн': 'simple', 'гэрэлтэй': 'bright', 'тухтай': 'cozy',
    'нэг': 'one', 'хоёр': 'two', 'гурван': 'three', 'гурав': 'three',
    'зүүн талд': 'on the left', 'баруун талд': 'on the right', 'голд': 'in the center',
    'хэвээр үлдээ': 'keep unchanged', 'хэвээр хадгал': 'keep unchanged',
    'өөрчлөхгүй': 'keep unchanged', 'болон': 'and', 'бас': 'and', 'мөн': 'and',
    'загварын': 'style', 'хэв маягийн': 'style', 'хэв маяг': 'style', 'интерьер': 'interior',
    'өрөө': 'room', 'өнгийн': '', 'өнгө': 'color', 'болгоорой': '', 'болго': '',
    'хий': '', 'хийгээрэй': '', 'үүсгэ': '', 'тохижуул': '', 'тохижуулаарай': '',
    'нэм': 'add', 'нэмээрэй': 'add', 'байрлуул': 'place', 'тавь': 'place',
    'байрлуулаарай': 'place', 'хийж': '', 'өгнө': '', 'өгөөч': '', 'өг': '', 'уу': '',
    'хийх': '', 'болгож': '', 'байлга': '', 'чимэглэ': 'decorate', 'зас': 'redesign',
    'байх': '', 'гоёмсог': 'elegant', 'тансаг': 'luxury', 'орчин': 'space',
    'байгалийн': 'natural', 'модны': 'wood', 'загвар': 'style', 'хэв маягтай': 'style', 'гоё': 'beautiful',
    'тавьж': 'place', 'орчны': 'ambient', 'дээр': 'on', 'маягтай': 'style', 'загвартай': 'style',
}
CYRILLIC = re.compile('[а-яёөү]+', re.I)
PHRASE = re.compile(r'(?<!\w)(' + '|'.join(map(re.escape, sorted(TERMS, key=len, reverse=True))) +
                    r')(?:тай|тэй|той|ыг|ийг|г|ны|ний|ын|ийн|нууд|нүүд|ууд|үүд)?(?!\w)', re.I)


def normalize(text):
    if not CYRILLIC.search(text):
        return text
    translated = PHRASE.sub(lambda m: TERMS[m[1].lower()], ' '.join(text.split()))
    unknown = CYRILLIC.findall(translated)
    if unknown:
        raise ServiceError(422, 'prompt_translation_required',
                           'Эдгээр үгийг англиар бичиж дахин оролдоно уу: ' + ', '.join(dict.fromkeys(unknown)))
    return re.sub(r'\s+([.,])', r'\1', ' '.join(translated.split()))


def build_prompt(request):
    text = normalize(request.prompt.strip())
    if not re.search('[a-z]', text, re.I):
        raise ServiceError(422, 'empty_prompt', 'Хүссэн тавилга, өнгө эсвэл загвараа тодорхой бичнэ үү.')
    parts = [text]
    if not re.search(r'\b(living room|bedroom|lounge|kitchen|dining room|office|bathroom)\b', text, re.I):
        parts.append('living room' if request.room_type == 'living' else 'bedroom')
    if not re.search(r'\b(modern|contemporary|scandinavian|nordic|minimal\w*|classic\w*|industrial|'
                     r'japandi|rustic|boho\w*|vintage|traditional|art deco|mid.century|style)\b', text, re.I):
        parts.append(STYLES[request.style])
    if not re.search(r'\b(black|white|green|blue|navy|gray|grey|beige|cream|brown|red|yellow|pink|'
                     r'purple|teal|orange|gold|sage|forest|ivory|charcoal|mustard|turquoise|burgundy|lavender|tan|color\w*|colour\w*)\b', text, re.I):
        parts.append(PALETTES[request.palette])
    # Avoid adding a lighting instruction when the user has already supplied one.
    photo = PHOTO
    if re.search(r'\b(night|dark room|evening|sunset|light\w*|dim|moody|daylight)\b', text, re.I):
        photo = photo.replace('natural daylight, ', '')
    return ' '.join(parts + [photo])


def negative_prompt(text):
    # Do not suppress deliberately requested elements such as wall text.
    return ', '.join(term for term in NEGATIVE.split(', ')
                     if not re.search(r'\b' + re.escape(term) + r'\b', text, re.I))


def prompt_inputs(pipe, text, negative):
    """Encode every CLIP context, padding CFG branches to equal sequence lengths."""
    import torch

    tokenizer = pipe.tokenizer
    width = tokenizer.model_max_length - 2
    tokens = [tokenizer(t, add_special_tokens=False, truncation=False, verbose=False).input_ids
              for t in (text, negative)]
    count = max((len(ids) + width - 1) // width for ids in tokens)
    if count <= 1:
        return dict(prompt=text, negative_prompt=negative), len(tokens[0]), count
    if count > 8:
        raise ServiceError(422, 'prompt_too_long', 'Тайлбар хэт урт байна. 600 хүртэл CLIP токен ашиглана уу.')

    def encode(ids):
        rows = []
        for index in range(count):
            chunk = ids[index * width:(index + 1) * width]
            rows.append([tokenizer.bos_token_id, *chunk, tokenizer.eos_token_id] +
                        [tokenizer.pad_token_id] * (width - len(chunk)))
        encoded = pipe.text_encoder(torch.tensor(rows, device=pipe._execution_device))[0]
        return encoded.reshape(1, -1, encoded.shape[-1])

    return dict(prompt_embeds=encode(tokens[0]), negative_prompt_embeds=encode(tokens[1])), len(tokens[0]), count
