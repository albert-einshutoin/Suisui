"""Build and check either the pinned exports or the actual independent Swift packages."""
import argparse
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
import shutil
import subprocess
import sys

import contracts
from verify import verify

HERE = Path(__file__).resolve().parent


def build_checkout(product, root, products_dir):
    name = contracts.PRODUCTS[product]
    package = products_dir / name
    scratch = root / product / '.build'
    subprocess.run(['swift', 'build', '--build-system', 'native', '--disable-automatic-resolution',
                    '--scratch-path', str(scratch), '-c', 'release', '--jobs', '1',
                    '--product', name.lower()], cwd=package, check=True)
    # Use the host's oracle even if the checkout's verifier or CLI wrapper changes.
    cli = scratch / 'release' / product
    shutil.copy2(scratch / 'release' / name.lower(), cli)
    verify(str(cli), contracts.contract(product))


def export(product, root):
    contracts.check(product)
    name = contracts.load(product)['title']
    kit, cli = name + 'Kit', name + 'CLI'
    package = root / product
    lib, tool = (package / 'Sources' / target for target in (kit, cli))
    lib.mkdir(parents=True)
    tool.mkdir()
    for source in [contracts.CORE / 'ProductWire.swift', contracts.CORE / product / f'{name}.swift',
                   contracts.CORE / product / f'{name}Contract.swift']:
        shutil.copyfile(source, lib / source.name)
    for file in ['schema.json', 'cases.json']:
        shutil.copyfile(contracts.contract(product) / file, package / file)
    for file in ['verify.py', 'bench.py']:
        shutil.copyfile(HERE / file, package / file)
    shutil.copyfile(contracts.ROOT / 'contracts' / 'README.md', package / 'README.md')
    (lib / 'Product.swift').write_text(f'''import Foundation

public enum Product {{
    public static let maxBytes = ProductWire.maxBytes

    public static func respond(_ request: Data) -> Data {{
        do {{
            return try ProductWire.respond({name}.self, to: request)
        }} catch ProductFailure.limit {{
            return Data(#"{{"transportError":"limit"}}"#.utf8)
        }} catch {{
            return Data(#"{{"transportError":"invalid"}}"#.utf8)
        }}
    }}
}}
''')
    (tool / 'main.swift').write_text(f'import {kit}\n' + (HERE / 'main.swift').read_text())
    (package / 'Package.swift').write_text(f'''// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "{name}", platforms: [.macOS(.v14)],
    products: [
        .library(name: "{kit}", targets: ["{kit}"]),
        .executable(name: "{product}", targets: ["{cli}"])
    ],
    targets: [
        .target(name: "{kit}"),
        .executableTarget(name: "{cli}", dependencies: ["{kit}"])
    ]
)
''')
    subprocess.run(['swift', 'build', '--build-system', 'native', '-c', 'release', '--jobs', '2'],
                   cwd=package, check=True)
    subprocess.run([sys.executable, 'verify.py', f'.build/release/{product}'], cwd=package, check=True)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('output', type=Path, help='Fresh output directory outside the source tree')
    parser.add_argument('--product', choices=contracts.PRODUCTS)
    parser.add_argument('--products-dir', type=Path, help='Build trusted local checkouts instead of exports')
    args = parser.parse_args()
    products = [args.product] if args.product else list(contracts.PRODUCTS)
    if args.products_dir:
        for product in products:
            contracts.check(product, products_dir=args.products_dir)
    destination = args.output.resolve()
    destination.mkdir(parents=True)
    with ThreadPoolExecutor(max_workers=2) as pool:
        if args.products_dir:
            list(pool.map(lambda p: build_checkout(p, destination, args.products_dir), products))
        else:
            list(pool.map(lambda p: export(p, destination), products))
