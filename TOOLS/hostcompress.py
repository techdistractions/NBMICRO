from collections import defaultdict
import struct

def pack_host(data):
    # All previous 3-byte prefixes are candidates. Keep longest match per
    # encoding class, since each class has a fixed token cost.
    n=len(data); matches=defaultdict(list); candidates=[]
    for i in range(n):
        short=(0,0); medium=(0,0); long=(0,0)
        key=data[i:i+3]
        if len(key)==3:
            for j in reversed(matches[key]):
                d=i-j
                if d>65535: break
                cap=min(127,n-i)
                # 3-byte prefix match known; overlap references allowed.
                l=3
                while l<cap and data[i+l]==data[i+l-d]: l+=1
                if d<=255 and l>short[0]: short=(l,d)
                if 256<=d<=4095 and min(l,19)>medium[0]:medium=(min(l,19),d)
                if d>255 and l>long[0]:long=(l,d)
                if short[0]==cap and medium[0]==min(cap,19) and long[0]==cap:break
            matches[key].append(i)
        candidates.append((short,medium,long))
    cost=[0]*(n+1);choice=[None]*n
    for i in range(n-1,-1,-1):
        best=min((1+l+cost[i+l],l,0,0) for l in range(1,min(127,n-i)+1))
        for cls,(maxlen,d) in enumerate(candidates[i],2):
            for l in range(3 if cls==2 else 4 if cls==3 else 5,maxlen+1):
                v=(cls+cost[i+l],l,d,cls)
                if v<best:best=v
        cost[i],l,d,cls=best;choice[i]=(l,d,cls)
    out=bytearray();i=0
    while i<n:
        l,d,cls=choice[i]
        if cls==2:out.extend((128+l,d))
        elif cls==3:out.extend((129,));out.extend(struct.pack('<H',((l-4)<<12)|d))
        elif cls==4:out.extend((128,l));out.extend(struct.pack('<H',d))
        else:out.append(l);out.extend(data[i:i+l])
        i+=l
    out.append(0);return bytes(out)


def pack_host_v2(data):
    """Host DATA only: 8 LZSS tokens per flag byte, 13-bit distance.
    A match encodes distance-1 (1..8192) and length-3 (3..10).
    Minimize exact byte count including flag groups. Expanded length in
    NBP2 header terminates the final group.
    """
    n=len(data); seen=defaultdict(list); matches=[]
    for i in range(n):
        key=data[i:i+3]; best=0; distance=0; cap=min(10,n-i)
        if cap>=3:
            for j in reversed(seen[key]):
                if i-j>8192:break
                length=3
                while length<cap and data[i+length]==data[j+length]:length+=1
                if length>best:best=length;distance=i-j
                if best==cap:break
            seen[key].append(i)
        matches.append((best,distance))
    cost=[[0]*8 for _ in range(n+1)]; choice=[[1]*8 for _ in range(n)]
    for i in range(n-1,-1,-1):
        best,distance=matches[i]
        for slot in range(8):
            nxt=(slot+1)&7;flag=int(slot==0)
            value=flag+1+cost[i+1][nxt];length=1
            for l in range(3,best+1):
                v=flag+2+cost[i+l][nxt]
                if v<value:value=v;length=l
            cost[i][slot]=value;choice[i][slot]=length
    out=bytearray();i=0;slot=0;head=0
    while i<n:
        if not slot:head=len(out);out.append(0)
        l=choice[i][slot]
        if l==1:out.append(data[i])
        else:
            out[head]|=1<<slot
            out.extend(struct.pack('<H',((l-3)<<13)|(matches[i][1]-1)))
        i+=l;slot=(slot+1)&7
    assert len(out)==cost[0][0]
    return bytes(out)


def pack_host_v3(data):
    """NBP3 host DATA only: MSB-first interleaved bit bytes and raw bytes.
    Literal = 0 + byte. Match = 1 + interlaced gamma(high(distance-1)+1)
    + raw low byte of distance-1 + interlaced gamma(length-1).
    Short matches of two bytes are legal. No guest runtime depends on this.
    Dynamic programming selects the minimum bit cost with matches up to 255
    bytes; the final partially used flag byte is zero padded.
    """
    n=len(data);seen=defaultdict(list);matches=[]
    for i in range(n):
        cap=min(255,n-i);distances=[0]*(cap+1);best=1
        if cap>=2:
            key=data[i:i+2]
            for j in reversed(seen[key]):
                d=i-j
                if d>65535:break
                length=2
                while length<cap and data[i+length]==data[j+length]:length+=1
                if length>best:
                    for k in range(best+1,length+1):distances[k]=d
                    best=length
                    if length==cap:break
            seen[key].append(i)
        matches.append(distances)
    cost=[0]*(n+1);choice=[(1,0)]*n
    gamma_cost=lambda v:2*v.bit_length()-1
    for i in range(n-1,-1,-1):
        best=9+cost[i+1];selected=(1,0)
        for length,d in enumerate(matches[i]):
            if not d:continue
            value=9+gamma_cost(((d-1)>>8)+1)+gamma_cost(length-1)+cost[i+length]
            if value<best:best=value;selected=(length,d)
        cost[i]=best;choice[i]=selected
    out=bytearray();mask=0;head=0
    def bit(v):
        nonlocal mask,head
        if not mask:head=len(out);out.append(0);mask=128
        if v:out[head]|=mask
        mask>>=1
    def gamma(v):
        assert v>0
        for k in range(v.bit_length()-2,-1,-1):bit(0);bit((v>>k)&1)
        bit(1)
    i=0
    while i<n:
        length,d=choice[i]
        if not d:bit(0);out.append(data[i])
        else:
            bit(1);gamma(((d-1)>>8)+1);out.append((d-1)&255);gamma(length-1)
        i+=length
    assert len(out)==(cost[0]+7)//8
    return bytes(out)
