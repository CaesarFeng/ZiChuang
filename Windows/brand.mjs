// Customize the verified Windows distribution without executing it or requiring Wine.
import { strict as assert } from 'node:assert';
import { readFileSync, writeFileSync } from 'node:fs';
import { Data, NtExecutable, NtExecutableResource, Resource } from 'resedit';

const [source, destination] = process.argv.slice(2);
if (source !== '--check' && (!source || !destination)) {
    throw new Error('Usage: node Windows/brand.mjs electron.exe ZiChuang.exe');
}

const { version, productName } = JSON.parse(readFileSync(new URL('package.json', import.meta.url), 'utf8'));
const ico = Data.IconFile.from(readFileSync(new URL('../Resources/AppIcon.ico', import.meta.url)));
const icons = ico.icons.map(item => item.data);
assert.deepEqual(icons.map(icon => icon.width), [16, 24, 32, 48, 64, 128, 256]);

const exe = NtExecutable.from(readFileSync(source === '--check' ? 0 : source));
assert.equal(exe.newHeader.fileHeader.machine, 0x8664, 'Expected x64 Electron');
const resources = NtExecutableResource.from(exe);
const groups = Resource.IconGroupEntry.fromEntries(resources.entries);
assert.equal(groups.length, 1);
Resource.IconGroupEntry.replaceIconsForResource(resources.entries, groups[0].id, groups[0].lang, icons);

const strings = {
    ProductName: productName,
    FileDescription: productName,
    CompanyName: 'ZiChuang',
    InternalName: 'ZiChuang',
    OriginalFilename: 'ZiChuang.exe',
    FileVersion: version,
    ProductVersion: version,
};
const [info] = Resource.VersionInfo.fromEntries(resources.entries);
const languages = info.getAllLanguagesForStringValues();
assert.ok(languages.length);
for (const language of languages) {
    info.setFileVersion(version + '.0', language.lang);
    info.setProductVersion(version + '.0', language.lang);
    info.setStringValues(language, strings);
}
info.outputToResourceEntries(resources.entries);
resources.outputResource(exe);
const result = exe.generate();

// Read back the compiled PE resources, including each PNG image in the icon group.
const verified = NtExecutable.from(result);
assert.equal(verified.newHeader.fileHeader.machine, 0x8664);
const { entries } = NtExecutableResource.from(verified);
const [group] = Resource.IconGroupEntry.fromEntries(entries);
const images = group.getIconItemsFromEntries(entries);
assert.equal(images.length, icons.length);
for (const [index, icon] of icons.entries()) {
    assert.equal(group.icons[index].width || 256, icon.width);
    assert.equal(group.icons[index].height || 256, icon.height);
    assert.ok(Buffer.from(images[index].bin).equals(Buffer.from(icon.bin)));
}
const [checked] = Resource.VersionInfo.fromEntries(entries);
for (const lang of languages) {
    const values = checked.getStringValues(lang);
    for (const [key, value] of Object.entries(strings)) assert.equal(values[key], value);
}
const [major, minor, patch] = version.split('.').map(Number);
for (const kind of ['fileVersion', 'productVersion']) {
    assert.equal(checked.fixedInfo[kind + 'MS'], major * 65536 + minor);
    assert.equal(checked.fixedInfo[kind + 'LS'], patch * 65536);
}

if (source !== '--check') writeFileSync(destination, Buffer.from(result), { flag: 'wx' });
console.log(`Verified ${productName} ${version} x64, ${images.length} icon sizes`);
