# Agent portraits · 智能体头像

The owner supplied `avatar-gpt.png`. It is the original 1080 × 1080 image, copied byte for byte. The other twelve portraits are 512 × 512 JPEGs. They were drawn in three square sheets with the built-in image generation tool and separated with macOS `sips`. The app applies the round mask. The source for Grok was the [existing Grok poster](../Recap/recap-grok.jpg). The other character references were supplied by the owner. The filename `avatar-cube.jpg` identifies Wenxin.

[Credits and usage notes · 参考图署名与使用说明](../Recap/Credits.txt)

These are unofficial illustrations.

`avatar-gpt.png` 直接使用用户提供的 1080 × 1080 原图，文件内容未变。其余 12 张由内置图像生成工具绘制成三张方形四格图，再用 macOS 的 `sips` 分格导出为 512 × 512 JPEG。圆形遮罩由应用绘制。Grok 的人物参考来自[现有战报海报](../Recap/recap-grok.jpg)，其他角色参考图由用户提供。`avatar-cube.jpg` 对应文心一言。

这些均为非官方插画。

## Prompts · 生成提示词

Each of the three calls used the shared prompt followed by one of the character groups below. Image 1 was `avatar-gpt.png`. Images 2 through 5 followed the order of the filenames in each group.

每次生成使用下方的通用提示词和对应组的角色描述。图 1 是 GPT 头像，图 2 至图 5 的人物顺序与各组文件名一致。英文为生成时使用的原文，中文为对应说明。

### Shared prompt · 通用提示词

```text
Use case: illustration-story. Produce ONE square 1:1 chibi avatar sprite sheet on pure white, precisely two columns and two rows of equal square cells, four independent hand-drawn head-and-shoulders illustrations. Imaginary cuts at exactly 50% width and height. No drawn grid, no separator, no visible frame, no circles, no drop shadows. Keep a slim white clearance on every side of each cell and never extend across the cuts. Center the four faces exactly at the four quarter-points. Render at maximum square resolution.

Image 1 is the style and composition sample only. Reproduce its endearing loose colored-pencil sketch, slightly broken grainy dark plum lines, soft pastel marker hatching with white paper showing through, lilac shadow strokes, sparkling huge jewel eyes, small blush dashes, cheerful expressive mouths, gentle head tilts, and tiny accent marks. Each portrait must have the same prominent OVERSIZED head as the first image, head and hair about 78% of each tile's height and 88% of its width, the face at its center, only a little of the fully clothed shoulders and collar. Keep signature hair ornaments and hands near the face within the inscribed round crop. The four characters should be distinct yet clearly drawn by one artist. No full bodies. No background scenes. No captions, words, signatures or watermarks. Do not copy the dragon character, horns or knot badge from image 1.

Images 2–5 are the four character identity references, in reading order. Faithfully preserve each one's eye color, hairstyle, costume neckline and emblems. Use the poses below.
```

生成一张正方形白底手绘 Q 版头像图集，精确分成两列两行等大的正方形。分割处位于画面宽高的中线，不画分隔线、边框、圆形或投影。四个头像相互独立，在各自格子中居中，四周稍留白，使用可用的最高方形分辨率。

图 1 只提供画风与构图。保留松软可爱的彩铅手绘感、略带颗粒和断笔的深紫褐色轮廓、带纸面留白的淡彩排线、浅紫阴影、明亮的大眼睛、短线腮红、活泼嘴型和略微歪头的姿态。头部连同头发约占各格高度的 78%、宽度的 88%。脸在中央，只露少许肩膀和衣领。发饰和手靠近面部，适合裁成圆形。四个角色各有特点，画风统一。省去全身、背景场景、说明文字、签名与水印。不要复制图 1 的龙角和结形徽章。

图 2 至图 5 依次对应左上、右上、左下、右下四个角色，保留各自的瞳色、发型、领口和徽饰。

### Claude, Gemini, Kimi, DeepSeek · Claude、Gemini、Kimi、DeepSeek

`avatar-claude.jpg` · `avatar-gemini.jpg` · `avatar-kimi.jpg` · `avatar-deepseek.jpg`

```text
Top left, image 2, Claude. Long copper-orange hair, warm amber eyes, orange sunburst flower on a black and ivory hair bow, cream ruffled high collar, matching orange flower brooch. A gentle open smile, hugging a small brown book.
Top right, image 3, Gemini. Periwinkle cat ears, indigo hair shading to lilac-pink tips, pink eye on viewer's left, amber eye on viewer's right, big iridescent four-point star barrette and navy collar. Playful cat smile, fingertip touching cheek.
Bottom left, image 4, Kimi. Silver-white hair, misty lavender eyes, white frill headband and silver moon with music note, navy ribbon with a single K pin. Soft smile, holding a tiny transparent rainbow prism beside her cheek.
Bottom right, image 5, DeepSeek. Dark ocean-blue flowing hair with turquoise tips, sideways soft whale fins beside ears, white frilly headband and navy ribbon on a white ruffled collar. Bright blue eyes and happy wide smile with a small hand waving.
```

左上角的 Claude 有铜橙色长发、琥珀色眼睛，黑白发带和奶油色荷叶高领上各有一朵橙色太阳花，微笑着抱住棕色小书。

右上角的 Gemini 有蓝紫色猫耳、靛蓝至粉紫的渐变长发。画面左眼粉红，右眼琥珀金。保留虹彩四角星发饰和藏蓝衣领，指尖点脸，露出调皮的猫咪笑容。

左下角的 Kimi 有银白长发和淡紫色眼睛，白色褶边发带上饰有银色弯月、音符和带 K 字别针的藏蓝蝴蝶结，手举彩虹三棱镜，轻轻微笑。

右下角的 DeepSeek 有深海蓝长发、青蓝发梢、鲸鱼耳鳍、白色褶边发带和海军蓝领结，蓝眼睛，笑着挥手。

### Grok, Qwen, Wenxin, Doubao · Grok、通义千问、文心一言、豆包

`avatar-grok.jpg` · `avatar-qwen.jpg` · `avatar-cube.jpg` · `avatar-doubao.jpg`

```text
Top left, image 2, Grok. Draw the blonde vampire only once. Honey-blonde twin tails with black hair bows, tiny gothic crown, blue eyes, pointed elf ears, little bat wings, black collar with burgundy trim and gold jewel. Mischievous smile with one little fang, hand under cheek. Omit the poster composition.
Top right, image 3, Qwen. Periwinkle hair with one thick side braid, violet eyes, tilted small navy and white cap with the three white petal motif, white mandarin collar. Smile above a small blue folding fan.
Bottom left, image 4, Wenxin. This is the seated heroine with flowing deep royal-blue hair and a single fine red streak, bright blue hollow geometric cube hairpin on viewer's right, blue-gray eyes, blue and white ruffled collar with a little navy bow. Gentle hopeful smile, holding a tiny navy book near her cheek. Keep the same close-up framing, no background equipment.
Bottom right, image 5, Doubao. The purple-haired heroine only, violet eyes and lilac high side ponytail on viewer's right fading to cyan at tips with a turquoise ring tie. White and purple athletic top with a blue collar. Laughing, making a V sign beside her cheek. Omit the secondary mascot head and ID card.
```

左上角的 Grok 只画一次金发吸血鬼角色，保留双马尾、黑蝴蝶结、小皇冠、蓝眼睛、尖耳和小蝙蝠翅膀。酒红边黑衣领配金色宝石。手托脸颊，调皮地笑，露出一颗小虎牙。省略原海报背景及排版。

右上角的通义千问有蓝紫色长发、粗侧辫和紫眼睛。蓝白小帽上有三瓣白色图案，白色中式立领，手拿蓝色折扇，微笑。

左下角的文心一言取自坐轮椅的角色。深蓝色长发间有一缕红发，画面右侧有蓝色镂空立方体发夹。灰蓝眼睛、蓝白荷叶领和深蓝色蝴蝶结，温柔微笑，脸旁抱着一本深蓝小书。近景头像省略背景设备。

右下角的豆包只画紫发角色，紫眼睛，画面右侧的淡紫高马尾渐变为青蓝色，配青色环形发圈。白紫运动上衣、蓝色领口，笑着在脸旁比 V。省略第二个玩偶头像和工牌。

### MiniMax, Yuanbao, Meta, GLM · MiniMax、腾讯元宝、Meta、智谱 GLM

`avatar-minimax.jpg` · `avatar-yuanbao.jpg` · `avatar-meta.jpg` · `avatar-glm.jpg`

```text
Top left, image 2, MiniMax. Coral-orange shaggy bob, peach-red eyes, cream visor cap with pink sound-wave emblem and side bow, spiral shell earrings, white jacket with coral piping and dark choker. Bright laughing smile with a hand saluting the cap.
Top right, image 3, Yuanbao. Long straight midnight charcoal hair shading into cool blue at tips. Teal eyes, gold hairpin with aqua tassel, red winter scarf and black cloak with white fluffy lining. A tender smile, holding her tiny red-scarved penguin charm up by her chin.
Bottom left, image 4, Meta. Fluffy warm ivory curls and upright cream alpaca ears, blue infinity hair clip, powder blue eyes, oversized cream hoodie with blue ties. Sleepily rubbing one closed eye with a sleeve-covered hand. A tiny yawn.
Bottom right, image 5, GLM. Long black hair, silver-gray eyes, wide black fox ears with white fluff, frilly black sleep mask perched on forehead with white closed lash embroidery, dark blue ribbon, single Z badge and pair of silver bells. Black and white ruffled blouse, sly knowing smile with fingertip at chin.
```

左上角的 MiniMax 有珊瑚橙短发和桃红色眼睛。奶油色帽子配粉色声波图案和侧边蝴蝶结，螺旋贝壳耳坠，白外套搭珊瑚色滚边和深色颈饰。灿烂地笑，抬手向帽沿敬礼。

右上角的腾讯元宝有黑色长直发和冷蓝色发梢，青绿色眼睛，金簪配浅蓝流苏，红围巾和白毛边黑斗篷。手提戴红围巾的小企鹅挂件，温和微笑。

左下角的 Meta 有蓬松象牙白卷发、奶白色羊驼耳和蓝色无穷符号发夹，浅蓝眼睛，奶油色宽松连帽衫配蓝色抽绳。袖子包着手揉一只闭上的眼睛，困倦地小小打个哈欠。

右下角的智谱 GLM 有黑色长发、银灰色眼睛和带白色绒毛的宽大黑狐耳，额头戴有闭眼睫毛刺绣的黑色蕾丝眼罩，配深蓝缎带、Z 字徽章和一对银铃。黑白荷叶边衬衫，指尖轻抵下巴，会心一笑。
