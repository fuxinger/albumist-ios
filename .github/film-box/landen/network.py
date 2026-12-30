"""The network that says what is where in a photo, for the iPhone (A272): DETR panoptic with a ResNet 50 (Facebook AI Research, Apache 2.0), written
plainly so that it becomes a Core ML program.

It sees one square of 800 x 800 points: the photo at its upper left, the rest in one colour (`LandingGrid`); `valid` says which of its 25 x 25 cells hold
photo. Its answer: for 200 x 200 cells how much of each is sky, building, tree, mountain, water, ground, something in front, other (`LandingPicture`).

    python3 network.py make <folder with pytorch_model.bin and config.json> <netz.mlpackage>
    python3 network.py check <folder> <netz.mlpackage> <photo ...>      only on a Mac: Core ML's answers beside PyTorch's

The app never brings it: it comes with the landscape's file (`OwnWorldLandings`). Needs torch 2.7 and coremltools 9.
"""
import json
import re
import sys

import numpy as np
import torch
import torch.nn.functional as F
from PIL import Image

SIDE, REST = 800, (124, 116, 104)
KINDS = (
    r"sky",
    r"building|house|roof|bridge|wall-(brick|stone|other|tile|wood)|window|skyscraper|door",
    r"tree|flower|bush",
    r"mountain|rock",
    r"sea|river|water",
    r"road|pavement|grass|snow|sand|dirt|gravel|playingfield|platform|railroad|stairs|floor",
    r"person|car|bus|truck|train|boat|motorcycle|bicycle|airplane|dog|bird|horse|cow|sheep|umbrella|backpack|handbag|fence|bench|traffic|stop sign"
    r"|potted|chair|banner|tent|net|pole",
)
# The panoptic classes that put several of COCO's together: their numbers have other names in the network's own list.
MERGED = {
    184: "tree", 185: "fence", 186: "ceiling", 187: "sky", 188: "cabinet", 189: "table", 190: "floor", 191: "pavement", 192: "mountain", 193: "grass",
    194: "dirt", 197: "building", 198: "rock", 199: "wall-other",
}


def kind(name):
    return next((i for i, words in enumerate(KINDS) if re.match(f"({words})", name.lower())), 7)


class Network(torch.nn.Module):
    def __init__(self, folder):
        super().__init__()
        weights = torch.load(f"{folder}/pytorch_model.bin", map_location="cpu", weights_only=True)
        with open(f"{folder}/config.json") as file:
            names = json.load(file)["id2label"]
        groups = np.zeros((251, 8), np.float32)
        for i in range(max(map(int, names)) + 1):
            groups[i, kind(MERGED.get(i) or names.get(str(i), "?"))] = 1
        self.register_buffer("groups", torch.tensor(groups))
        self.register_buffer("mean", torch.tensor([0.485, 0.456, 0.406]).view(1, 3, 1, 1))
        self.register_buffer("spread", torch.tensor([0.229, 0.224, 0.225]).view(1, 3, 1, 1))
        steps = torch.arange(128, dtype=torch.float32)
        self.register_buffer("divisor", 10000 ** (2 * torch.div(steps, 2, rounding_mode="floor") / 128))
        self.w = {k: v.float() for k, v in weights.items() if v.is_floating_point()}
        self.fold()
        for k, v in self.w.items():
            self.register_buffer(k.replace(".", "/"), v)

    def fold(self):
        """The frozen batch norms go into the convolution before them."""
        for name in [k[: -len("running_mean")] for k in self.w if k.endswith("running_mean")]:
            before = name.replace("bn", "conv").replace("downsample.1", "downsample.0")
            scale = self.w[name + "weight"] / (self.w[name + "running_var"] + 1e-5).sqrt()
            self.w[before + "bias"] = self.w[name + "bias"] - self.w[name + "running_mean"] * scale
            self.w[before + "weight"] = self.w[before + "weight"] * scale.view(-1, 1, 1, 1)
        self.w = {k: v for k, v in self.w.items() if not ("backbone" in k and (".bn" in k or "downsample.1." in k))}

    def g(self, name):
        return getattr(self, name.replace(".", "/"))

    def conv(self, x, name, stride=1, pad=0):
        return F.conv2d(x, self.g(name + ".weight"), self.g(name + ".bias"), stride, pad)

    def linear(self, x, name):
        return F.linear(x, self.g(name + ".weight"), self.g(name + ".bias"))

    def norm(self, x, name):
        return F.layer_norm(x, (256,), self.g(name + ".weight"), self.g(name + ".bias"))

    def group(self, x, number):
        name = f"mask_head.gn{number}"
        return F.relu(F.group_norm(self.conv(x, f"mask_head.lay{number}", 1, 1), 8, self.g(name + ".weight"), self.g(name + ".bias")))

    def backbone(self, x):
        base, levels = "detr.model.backbone.conv_encoder.model.", []
        x = F.max_pool2d(F.relu(self.conv(x, base + "conv1", 2, 3)), 3, 2, 1)
        for layer, count in ((1, 3), (2, 4), (3, 6), (4, 3)):
            for i in range(count):
                name, stride = f"{base}layer{layer}.{i}.", 2 if i == 0 and layer > 1 else 1
                y = F.relu(self.conv(x, name + "conv1"))
                y = self.conv(F.relu(self.conv(y, name + "conv2", stride, 1)), name + "conv3")
                x = F.relu((self.conv(x, name + "downsample.0", stride) if i == 0 else x) + y)
            levels.append(x)
        return levels

    def attend(self, query, key, value, name, shut=None):
        def heads(x, part):
            return self.linear(x, name + part).view(1, -1, 8, 32).transpose(1, 2)

        weight = torch.matmul(heads(query, "q_proj") * 32**-0.5, heads(key, "k_proj").transpose(2, 3))
        if shut is not None:
            weight = weight + shut
        return self.linear(torch.matmul(weight.softmax(-1), heads(value, "v_proj")).transpose(1, 2).reshape(1, -1, 256), name + "out_proj")

    def places(self, valid):
        parts = []
        for way in (1, 2):
            steps = torch.cumsum(valid, way)
            steps = steps / (steps.amax((1, 2), keepdim=True) + 1e-6) * 6.283185307
            steps = steps[..., None] / self.divisor
            parts.append(torch.stack((steps[..., 0::2].sin(), steps[..., 1::2].cos()), 4).flatten(3))
        return torch.cat(parts, 3).flatten(1, 2)

    def forward(self, picture, valid):
        c2, c3, c4, c5 = self.backbone((picture / 255 - self.mean) / self.spread)
        h, w = int(c5.shape[-2]), int(c5.shape[-1])
        small = self.conv(c5, "detr.model.input_projection")
        x, place, out = small.flatten(2).transpose(1, 2), self.places(valid), (1 - valid).flatten(1) * -1e4
        shut = out[:, None, None, :]
        for i in range(6):
            name = f"detr.model.encoder.layers.{i}."
            x = self.norm(x + self.attend(x + place, x + place, x, name + "self_attn.", shut), name + "self_attn_layer_norm")
            x = self.norm(x + self.linear(F.relu(self.linear(x, name + "fc1")), name + "fc2"), name + "final_layer_norm")
        asks = self.g("detr.model.query_position_embeddings.weight")[None]
        q = torch.zeros_like(asks)
        for i in range(6):
            name = f"detr.model.decoder.layers.{i}."
            q = self.norm(q + self.attend(q + asks, q + asks, q, name + "self_attn."), name + "self_attn_layer_norm")
            q = self.norm(q + self.attend(q + asks, x + place, x, name + "encoder_attn.", shut), name + "encoder_attn_layer_norm")
            q = self.norm(q + self.linear(F.relu(self.linear(q, name + "fc1")), name + "fc2"), name + "final_layer_norm")
        q = self.norm(q, "detr.model.decoder.layernorm")
        shares = torch.matmul(self.linear(q, "detr.class_labels_classifier").softmax(-1), self.groups)[0]
        keys = self.conv(x.transpose(1, 2).view(1, 256, h, w), "bbox_attention.k_linear") if self.g("bbox_attention.k_linear.weight").dim() == 4 \
            else self.linear(x, "bbox_attention.k_linear").transpose(1, 2)
        asked = (self.linear(q, "bbox_attention.q_linear") * 32**-0.5).view(100, 8, 32).transpose(0, 1)
        look = torch.matmul(asked, keys.reshape(8, 32, h * w)).transpose(0, 1) + out.view(1, 1, h * w)
        look = look.reshape(100, 8 * h * w).softmax(-1).view(100, 8, h, w)
        sides = [self.conv(level, f"mask_head.adapter{i}") for i, level in ((1, c4), (2, c3), (3, c2))]
        kinds = 0
        # Ten at a time: all hundred things at once would need hundreds of megabytes.
        for start in range(0, 100, 10):
            y = self.group(self.group(torch.cat([small.expand(10, -1, -1, -1), look[start:start + 10]], 1), 1), 2)
            for number, side in enumerate(sides):
                y = self.group(side + F.interpolate(y, size=(int(side.shape[-2]), int(side.shape[-1])), mode="nearest"), number + 3)
            y = torch.sigmoid(self.conv(y, "mask_head.out_lay", 1, 1))
            rows, columns = int(y.shape[-2]), int(y.shape[-1])
            kinds = kinds + torch.matmul(shares[start:start + 10].t(), y.view(10, rows * columns)).view(1, 8, rows, columns)
        # 1e-4: a smaller number is nothing in half precision, and a cell without any share would be divided by it.
        return kinds / (kinds.sum(1, keepdim=True) + 1e-4)


def square(photo):
    share = SIDE / max(photo.size)
    w, h = round(photo.width * share), round(photo.height * share)
    points = np.empty((SIDE, SIDE, 3), np.uint8)
    points[:] = REST
    points[:h, :w] = np.asarray(photo.resize((w, h), Image.BILINEAR))
    valid = np.zeros((1, 25, 25), np.float32)
    valid[0, : -(-h // 32), : -(-w // 32)] = 1
    return points, valid, -(-w // 4), -(-h // 4)


def make(folder, target):
    import coremltools as ct
    import coremltools.optimize.coreml as smaller

    with torch.no_grad():
        traced = torch.jit.trace(Network(folder).eval(), (torch.zeros(1, 3, SIDE, SIDE), torch.ones(1, 25, 25)), check_trace=False)
    model = ct.convert(
        traced, convert_to="mlprogram", minimum_deployment_target=ct.target.iOS18, compute_precision=ct.precision.FLOAT16,
        inputs=[ct.ImageType("picture", shape=(1, 3, SIDE, SIDE), color_layout=ct.colorlayout.RGB), ct.TensorType("valid", shape=(1, 25, 25))],
        outputs=[ct.TensorType("kinds", dtype=np.float32)],
    )
    rule = smaller.OpLinearQuantizerConfig(mode="linear_symmetric", granularity="per_channel", weight_threshold=2048)
    model = smaller.linear_quantize_weights(model, config=smaller.OptimizationConfig(global_config=rule))
    model.short_description = "What is where in a photo (DETR panoptic, facebook/detr-resnet-50-panoptic)"
    model.author, model.license = "Facebook AI Research", "Apache 2.0"
    model.save(target)
    print("LANDING_NETWORK made", target)


def check(folder, target, photos):
    import coremltools as ct

    model, network, most = ct.models.MLModel(target), Network(folder).eval(), 0.0
    for photo in photos:
        points, valid, w, h = square(Image.open(photo).convert("RGB"))
        with torch.no_grad():
            right = network(torch.tensor(points.astype(np.float32).transpose(2, 0, 1)[None]), torch.tensor(valid))[0].numpy()[:, :h, :w]
        mine = model.predict({"picture": Image.fromarray(points), "valid": valid})["kinds"][0][:, :h, :w]
        off = np.abs(mine - right)
        apart = float(((mine[0] > 0.5) != (right[0] > 0.5)).mean())
        most = max(most, apart)
        print(f"LANDING_NETWORK {photo.rsplit('/', 1)[-1]} off mean {off.mean():.4f} most {off.max():.3f}, sky apart {apart:.5f}")
    print(f"LANDING_NETWORK verdict={'right' if most < 0.02 else 'WRONG'} sky apart at most {most:.5f}")
    return 0 if most < 0.02 else 1


if __name__ == "__main__":
    if sys.argv[1:2] == ["make"] and len(sys.argv) == 4:
        make(*sys.argv[2:])
    elif sys.argv[1:2] == ["check"] and len(sys.argv) > 4:
        raise SystemExit(check(sys.argv[2], sys.argv[3], sys.argv[4:]))
    else:
        raise SystemExit(__doc__)
