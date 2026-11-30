"""Independent unpack of the host's on-disk DATA; no emulator or build symbols."""
import struct

def host_data(exe):
    ne=struct.unpack_from('<I',exe,60)[0]
    seg=ne+struct.unpack_from('<H',exe,ne+0x22)[0]
    do,dl=struct.unpack_from('<HH',exe,seg+8)
    do <<= struct.unpack_from('<H',exe,ne+0x32)[0]
    raw=exe[do:do+dl]
    # Marker appears only at the beginning of the packed tail of host DATA.
    p=-1
    for marker in (b'NBP3',b'NBP2',b'NBP1'):
        pos=raw.find(marker,16)
        while pos>=0:
            if pos+8<=len(raw) and pos+8+struct.unpack_from('<H',raw,pos+4)[0]==len(raw):
                p=pos;break
            pos=raw.find(marker,pos+4)
        if p>=0:break
    if p<0:return raw
    packedlen,rawlen=struct.unpack_from('<HH',raw,p+4)
    assert p+8+packedlen==len(raw) and 0<packedlen<=18432
    i=p+8;out=bytearray()
    if raw[p:p+4]==b'NBP3':
        mask=0;flags=0
        def bit():
            nonlocal i,mask,flags
            if not mask:flags=raw[i];i+=1;mask=128
            v=bool(flags&mask);mask>>=1;return v
        def gamma():
            v=1
            while not bit():
                v=(v<<1)|bit()
                assert v<=65535
            return v
        while len(out)<rawlen:
            if not bit():out.append(raw[i]);i+=1;continue
            high=gamma()-1;dist=(high<<8)+raw[i]+1;i+=1
            length=gamma()+1
            assert dist<=len(out) and len(out)+length<=rawlen
            for _ in range(length):out.append(out[-dist])
        assert i==len(raw) and len(out)==rawlen
        return raw[:p]+out
    if raw[p:p+4]==b'NBP2':
        while len(out)<rawlen:
            flags=raw[i];i+=1
            for bit in range(8):
                if len(out)==rawlen:break
                if flags&(1<<bit):
                    pair=struct.unpack_from('<H',raw,i)[0];i+=2
                    length=(pair>>13)+3;dist=(pair&8191)+1
                    assert dist<=len(out) and len(out)+length<=rawlen
                    for _ in range(length):out.append(out[-dist])
                else:out.append(raw[i]);i+=1
        assert i==len(raw) and len(out)==rawlen
        return raw[:p]+out
    while True:
        n=raw[i];i+=1
        if not n:break
        if n<128:
            out.extend(raw[i:i+n]);i+=n
        else:
            if n==128:
                length=raw[i];dist=struct.unpack_from('<H',raw,i+1)[0];i+=3
                assert 5<=length<=127 and dist>255
            elif n==129:
                packed=struct.unpack_from('<H',raw,i)[0];i+=2
                length=(packed>>12)+4;dist=packed&4095
                assert dist>255
            else:
                dist=raw[i];i+=1;length=n-128
                assert n>=131
            assert 0<dist<=len(out)
            for _ in range(length):out.append(out[-dist])
        assert len(out)<=rawlen
    assert i==len(raw) and len(out)==rawlen
    return raw[:p]+out
